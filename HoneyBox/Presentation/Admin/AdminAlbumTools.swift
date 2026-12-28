import SwiftUI

enum AlbumEditorSheet: String, Identifiable {
    case details, tags
    var id: String { rawValue }
    var title: String { self == .details ? "Edit Album" : "Edit Tags" }
}

@Observable
final class AdminAlbumTools {
    var sheet: AlbumEditorSheet?
    var updatedCover: Int?
    private var didClose = false

    func closeOnce(_ dismiss: () -> Void) {
        guard !didClose else { return }
        didClose = true
        dismiss()
    }

    var selecting = false
    var selected = Set<Int>()
    var quickDelete = false
    var confirmQuickDelete = false
    // Keep the original target even if the feed advances while the alert is open.
    struct Deletion: Equatable {
        let albumId: Int
        let title: String
        let fileCount: Int
        let files: [Int]?

        init(_ album: AlbumDetail, files: [Int]? = nil) {
            albumId = album.id
            title = album.title
            fileCount = album.mediaItems.count
            self.files = files
        }
    }
    var deletion: Deletion?
    var advanceOnDismiss = false
    let action = AdminAction()

    func endSelection() {
        selecting = false
        selected.removeAll()
    }

    func toggle(_ id: Int) {
        if !selected.insert(id).inserted { selected.remove(id) }
    }
}

struct AdminAlbumMenu: View {
    let album: AlbumDetail
    @Bindable var tools: AdminAlbumTools
    @AppStorage(AppPreferences.instantDelete) private var instantDelete = false

    var body: some View {
        if tools.selecting || tools.quickDelete {
            Button("Done", systemImage: "checkmark") {
                tools.endSelection()
                tools.quickDelete = false
            }
        } else {
            Menu("Manage Album", systemImage: "ellipsis") {
                Button("Edit Details", systemImage: "pencil") { tools.sheet = .details }
                Button("Edit Tags", systemImage: "tag") { tools.sheet = .tags }
                Button("Select Media", systemImage: "checkmark.circle") { tools.selecting = true }
                Divider()
                Button("Quick Delete", systemImage: "trash.circle") {
                    if instantDelete { tools.quickDelete = true }
                    else { tools.confirmQuickDelete = true }
                }
                Button("Delete Album", systemImage: "trash", role: .destructive) { tools.deletion = .init(album) }
            }
        }
    }
}

struct AdminMediaActions: View {
    let store: AdminStore
    let tools: AdminAlbumTools
    let album: AlbumDetail
    let mediaId: Int
    let isCover: Bool

    var body: some View {
        Button(isCover ? "Current Cover" : "Set as Cover", systemImage: "photo.badge.checkmark") {
            tools.action.perform(store, .album(album.id, AdminAlbumPatch(coverMediaId: mediaId))) { _ in
                tools.updatedCover = mediaId
                tools.endSelection()
            }
        }
        .disabled(isCover)
        Button("Delete File", systemImage: "trash", role: .destructive) {
            tools.deletion = .init(album, files: [mediaId])
        }
    }
}

struct AdminAlbumControls: ViewModifier {
    @ObservedObject var env: AppEnvironment
    let album: AlbumDetail?
    @Bindable var tools: AdminAlbumTools
    var next: (() -> Void)?
    let close: () -> Void
    @Environment(\.scenePhase) private var phase

    @ViewBuilder func body(content: Content) -> some View {
        if env.adminEnabled, let album {
            content
                .safeAreaInset(edge: .bottom) {
                    if tools.selecting {
                        HStack(spacing: 16) {
                            Text("\(tools.selected.count) selected")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            if tools.selected.count == 1, let id = tools.selected.first, id != album.coverMediaId {
                                Button("Set Cover", systemImage: "photo") {
                                    tools.action.perform(env.admin, .album(album.id, AdminAlbumPatch(coverMediaId: id))) { _ in
                                        tools.endSelection()
                                    }
                                }
                                .buttonStyle(.glass)
                            }
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                tools.deletion = .init(album, files: tools.selected.sorted())
                            }
                            .buttonStyle(.glass)
                            .labelStyle(.iconOnly)
                            .disabled(tools.selected.isEmpty)
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(.bar)
                    }
                }
                .sheet(item: $tools.sheet, onDismiss: {
                    if tools.advanceOnDismiss {
                        tools.advanceOnDismiss = false
                        next?()
                    }
                }) { editor in
                    AlbumEditor(env: env, id: album.id, editor: editor, queue: next != nil) {
                        tools.advanceOnDismiss = true
                    }
                }
                .alert("Enable Quick Delete?", isPresented: $tools.confirmQuickDelete) {
                    Button("Cancel", role: .cancel) {}
                    Button("Enable", role: .destructive) { tools.quickDelete = true }
                } message: {
                    Text("Each red trash button immediately deletes that file from the server. This mode ends when you leave this album.")
                }
                .onChange(of: phase) { if phase != .active { tools.quickDelete = false } }
                .onChange(of: tools.action.error) { if tools.action.error != nil { tools.quickDelete = false } }
                .onDisappear { tools.quickDelete = false }
                .modifier(AdminDeletionControls(store: env.admin, tools: tools) { deleted in
                    if deleted { close() }
                })
                .adminOperation(tools.action)
        } else {
            content
        }
    }
}

struct AdminDeletionControls: ViewModifier {
    let store: AdminStore
    let tools: AdminAlbumTools
    var completion: ((Bool) -> Void)?
    @AppStorage(AppPreferences.instantDelete) private var instantDelete = false

    func body(content: Content) -> some View {
        let request = tools.deletion
        content
            .onChange(of: request) { _, target in
                guard instantDelete, let target else { return }
                tools.deletion = nil
                perform(target)
            }
            .alert(title(for: request), isPresented: Binding(
                get: { !instantDelete && tools.deletion != nil },
                set: { if !$0 { tools.deletion = nil } }
            ), presenting: request) { target in
                Button("Cancel", role: .cancel) {}
                Button("Delete Permanently", role: .destructive) { perform(target) }
            } message: { target in
                if let ids = target.files {
                    Text(ids.count >= target.fileCount
                         ? "This will also delete the empty album “\(target.title)”. This cannot be undone."
                         : "The selected files will be permanently removed from the server.")
                } else {
                    Text("The album and all \(target.fileCount) files will be permanently deleted from the server.")
                }
            }
    }

    private func title(for target: AdminAlbumTools.Deletion?) -> String {
        guard let target else { return "" }
        guard let ids = target.files else { return "Delete “\(target.title)”?" }
        return ids.count == 1 ? "Delete this file?" : "Delete \(ids.count) files?"
    }

    private func perform(_ target: AdminAlbumTools.Deletion) {
        if let ids = target.files {
            tools.action.perform(store, .removeMedia(ids)) { receipt in
                tools.endSelection()
                completion?(receipt.albumDeleted == true || receipt.deletedAlbumIds?.contains(target.albumId) == true)
            }
        } else {
            tools.action.perform(store, .delete(.albums, target.albumId)) { _ in completion?(true) }
        }
    }
}

struct AdminViewerControls: ViewModifier {
    @ObservedObject var env: AppEnvironment
    let tools: AdminAlbumTools
    let close: () -> Void

    func body(content: Content) -> some View {
        if env.adminEnabled {
            content
                .modifier(AdminDeletionControls(store: env.admin, tools: tools) { _ in close() })
                .adminOperation(tools.action)
        } else {
            content
        }
    }
}

struct AlbumEditor: View {
    @ObservedObject var env: AppEnvironment
    let id: Int
    let editor: AlbumEditorSheet
    let queue: Bool
    let advance: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var album: AdminAlbum?
    @State private var failure: String?
    @State private var retry = 0

    var body: some View {
        NavigationStack {
            Group {
                if let album {
                    if editor == .details { AdminAlbumMetadata(album: album) }
                    else {
                        AdminLoad(resource: .tags) {
                            AdminAssignments(album: album, queue: queue, advance: advance)
                        }
                    }
                } else {
                    DetailPlaceholder(offline: env.connection.state.isConfirmedOffline, error: failure) { retry += 1 }
                }
            }
            .navigationTitle(editor.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }.disabled(env.admin.saving)
                }
            }
        }
        .environment(env.admin)
        .task(id: "\(retry)-\(env.connection.state.isConfirmedOffline)") {
            guard album == nil, !env.connection.state.isConfirmedOffline else { return }
            failure = nil
            do { album = try await env.api.adminRead("albums/\(id)") }
            catch HoneyBaseAPIError.httpStatus(404, _) {
                env.admin.removedAlbum(id)
                dismiss()
            } catch {
                if !TaskCancellation.isCancellation(error) { failure = AdminStore.message(error) }
            }
        }
    }
}

private struct AdminAlbumMetadata: View {
    @Environment(AdminStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let album: AdminAlbum
    @State private var title: String
    @State private var hasDate: Bool
    @State private var date: Date
    @State private var action = AdminAction()

    private static let formatter: DateFormatter = {
        let result = DateFormatter()
        result.locale = Locale(identifier: "en_US_POSIX")
        result.calendar = Calendar(identifier: .gregorian)
        result.dateFormat = "yyyy-MM-dd"
        return result
    }()

    init(album: AdminAlbum) {
        self.album = album
        _title = State(initialValue: album.title)
        _hasDate = State(initialValue: album.releaseDate != nil)
        _date = State(initialValue: album.releaseDate.flatMap(Self.formatter.date(from:)) ?? .now)
    }

    var body: some View {
        let dateValue = hasDate ? Self.formatter.string(from: date) : nil
        let changedDate = dateValue != album.releaseDate
        let changedTitle = title.adminTrimmed != album.title
        Form {
            Section("Title") { TextField("Title", text: $title, axis: .vertical) }
            Section {
                Toggle("Release Date", isOn: $hasDate)
                if hasDate { DatePicker("Date", selection: $date, displayedComponents: .date) }
            }
        }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", systemImage: "checkmark") {
                    let patch = AdminAlbumPatch(title: changedTitle ? title.adminTrimmed : nil,
                                                releaseDate: changedDate ? dateValue : nil,
                                                clearReleaseDate: changedDate && !hasDate)
                    action.perform(store, .album(album.id, patch)) { _ in dismiss() }
                }
                .disabled(title.adminTrimmed.isEmpty || (!changedTitle && !changedDate))
            }
        }
        .adminOperation(action)
    }
}
