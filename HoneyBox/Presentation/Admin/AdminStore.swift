import SwiftUI

@MainActor @Observable
final class AdminStore {
    let api: HoneyBaseAPIClient
    private(set) var stats: AdminStats?
    private(set) var artists: [AdminArtist] = []
    private(set) var works: [AdminEntry] = []
    private(set) var characters: [AdminEntry] = []
    private(set) var saving = false
    private(set) var revision = 0
    // Known deletions can be applied locally without replacing a paginated list.
    private(set) var lastReloadRevision = 0
    private var removed: [AdminKind: Set<Int>] = [:]
    var removedAlbums: Set<Int> { removed[.albums] ?? [] }

    func remainingAlbums<Album: Identifiable>(_ items: [Album]) -> [Album] where Album.ID == Int {
        let deleted = removedAlbums
        guard !deleted.isEmpty else { return items }
        return items.filter { !deleted.contains($0.id) }
    }

    func wasRemoved(_ kind: AdminKind, id: Int) -> Bool {
        removed[kind]?.contains(id) == true
    }

    var didChange: (() -> Void)?

    init(api: HoneyBaseAPIClient) { self.api = api }

    func entries(_ kind: AdminKind) -> [AdminEntry] {
        switch kind {
        case .authors: artists.map { AdminEntry(id: $0.id, name: $0.name, thumbnail: $0.avatarUrl, count: $0.albumCount) }
        case .works: works
        case .characters: characters
        case .albums: []
        }
    }

    enum Resource { case stats, artists, tags, filters }

    func load(_ resource: Resource) async throws {
        switch resource {
        case .stats: stats = try await api.adminRead("stats")
        case .artists: artists = try await api.adminRead("authors")
        case .tags:
            let tags: AdminTags = try await api.adminRead("tags")
            works = tags.works.map {
                AdminEntry(id: $0.id, name: $0.name, altNames: $0.altNames,
                           count: $0.albumCount, characterCount: $0.characterCount)
            }
            characters = tags.characters.map(\.entry)
        case .filters:
            async let artists: Void = load(.artists)
            async let tags: Void = load(.tags)
            _ = try await (artists, tags)
        }
    }

    func apply(_ change: AdminChange) async throws -> AdminReceipt {
        guard !saving else { throw AdminError.failed("Please wait for the current request.") }
        saving = true
        defer { saving = false }
        do {
            let receipt = try await api.applyAdminChange(change)
            switch change {
            case .delete(let kind, let id), .merge(let kind, let id, _):
                removed[kind, default: []].insert(id)
            default: break
            }
            if let ids = receipt.deletedAlbumIds {
                removed[.albums, default: []].formUnion(ids)
            }
            let removedAlbum: Bool
            switch change {
            case .delete(.albums, _): removedAlbum = true
            case .removeMedia: removedAlbum = receipt.deletedAlbumIds?.isEmpty == false
            default: removedAlbum = false
            }
            invalidate(deletionOnly: removedAlbum)
            return receipt
        } catch {
            switch error {
            case HoneyBaseAPIError.httpStatus(404, _), HoneyBaseAPIError.decoding, AdminError.invalidResponse:
                invalidate()
            default: break
            }
            if NetworkRecovery.isTransportFailure(error) {
                invalidate()
                throw AdminError.failed("The connection was interrupted. Refresh to check whether the change was saved.")
            }
            throw error
        }
    }

    func removedAlbum(_ id: Int) {
        if removed[.albums, default: []].insert(id).inserted { invalidate(deletionOnly: true) }
    }

    func invalidate(deletionOnly: Bool = false) {
        revision += 1
        if !deletionOnly { lastReloadRevision = revision }
        didChange?()
    }

    static func message(_ error: Error) -> String {
        switch error {
        case HoneyBaseAPIError.httpStatus(403, _):
            return "HoneyBase did not receive the required admin header."
        case HoneyBaseAPIError.httpStatus(503, _):
            return "The library is busy. No changes were made. Please try again later."
        case HoneyBaseAPIError.httpStatus(let status, let body):
            if let body, let payload = try? JSONDecoder().decode(AdminMessage.self, from: Data(body.utf8)) {
                return payload.detail
            }
            return status == 404 ? "This item is no longer available." : "HoneyBase returned HTTP \(status)."
        case HoneyBaseAPIError.decoding:
            return "HoneyBase returned an unexpected response. Refresh to check the latest data."
        default: return error.localizedDescription
        }
    }

    private struct AdminMessage: Decodable {
        let detail: String
        private struct Validation: Decodable { let msg: String }
        enum CodingKeys: CodingKey { case detail }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            if let message = try? c.decode(String.self, forKey: .detail) { detail = message }
            else { detail = try c.decode([Validation].self, forKey: .detail).map(\.msg).joined(separator: "\n") }
        }
    }
}

/// A committed deletion can still report filesystem errors.
@MainActor @Observable
final class AdminAction {
    var error: String?
    var warning: String?
    var running = false
    var afterWarning: (() -> Void)?

    func perform(_ store: AdminStore, _ change: AdminChange, completion: @escaping (AdminReceipt) -> Void) {
        guard !running else { return }
        running = true
        Task {
            defer { running = false }
            do {
                let receipt = try await store.apply(change)
                var messages = [String]()
                if let errors = receipt.fileErrors, !errors.isEmpty {
                    messages.append("HoneyBase saved the change, but \(errors.count) file operations failed. Check the server.")
                }
                if let missing = receipt.missingMediaIds, !missing.isEmpty {
                    messages.append("\(missing.count) selected items were already missing.")
                }
                if messages.isEmpty { completion(receipt) }
                else {
                    afterWarning = { completion(receipt) }
                    warning = messages.joined(separator: "\n")
                }
            } catch {
                if !TaskCancellation.isCancellation(error) { self.error = AdminStore.message(error) }
            }
        }
    }
}

extension View {
    func adminOperation(_ action: AdminAction) -> some View {
        disabled(action.running)
            .interactiveDismissDisabled(action.running)
            .navigationBarBackButtonHidden(action.running)
            .overlay {
                if action.running { ProgressView().padding(20).background(.regularMaterial, in: Circle()) }
            }
            .alert("Couldn’t save changes", isPresented: Binding(
                get: { action.error != nil }, set: { if !$0 { action.error = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: { Text(action.error ?? "") }
            .alert("Changes saved", isPresented: Binding(
                get: { action.warning != nil }, set: { if !$0 { action.warning = nil } }
            )) {
                Button("OK") {
                    let finish = action.afterWarning
                    action.afterWarning = nil
                    finish?()
                }
            } message: { Text(action.warning ?? "") }
    }
}

struct AdminLoad<Content: View>: View {
    @Environment(AdminStore.self) private var store
    let resource: AdminStore.Resource
    @ViewBuilder let content: () -> Content
    @State private var ready = false
    @State private var error: String?
    @State private var retry = 0

    var body: some View {
        Group {
            if ready { content() }
            else { DetailPlaceholder(offline: false, error: error) { retry += 1 } }
        }
        .task(id: retry) {
            guard !ready else { return }
            error = nil
            do { try await store.load(resource); ready = true }
            catch { if !TaskCancellation.isCancellation(error) { self.error = AdminStore.message(error) } }
        }
    }
}

extension String {
    var adminTrimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
