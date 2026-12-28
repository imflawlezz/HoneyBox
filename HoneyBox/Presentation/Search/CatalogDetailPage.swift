import SwiftUI

protocol CatalogDetail {
    var name: String { get }
    var albums: [AlbumCard]? { get }
}

extension WorkDetail: CatalogDetail {}
extension CharacterDetail: CatalogDetail {}

struct CatalogDetailPage<Detail: CatalogDetail, Header: View>: View {
    @ObservedObject var env: AppEnvironment
    let source: AlbumQuery.Source
    var initial: Detail? = nil
    let fetch: () async throws -> Detail
    @ViewBuilder let header: (Detail, CGFloat) -> Header

    @Environment(\.dismiss) private var dismiss
    @State private var loadedRevision = 0
    @State private var pages = AlbumPages()
    @State private var detail: Detail?
    @State private var filter: AlbumFilterOption = .all
    @State private var headerVisible = true
    @State private var error: String?
    @State private var retry = 0

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                if let detail {
                    VStack(spacing: 18) {
                        header(detail, geo.size.width)
                            .onScrollVisibilityChange(threshold: 0.15) { headerVisible = $0 }
                        AlbumBrowserSection(
                            env: env, albums: detail.albums ?? [], width: geo.size.width, filter: filter, source: source, pages: pages
                        )
                        .id(ObjectIdentifier(pages))
                    }
                    .padding(.top, 8)
                }
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationBarTitleDisplayMode(.inline)
        .navigationTitle(headerVisible ? "" : detail?.name ?? "")
        .toolbar {
            ConnectionToolbar(connection: env.connection)
            if env.adminEnabled, detail != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    switch source {
                    case .work(let id):
                        AdminProfileButton(env: env, kind: .works, id: id) { dismiss() }
                    case .character(let id):
                        AdminProfileButton(env: env, kind: .characters, id: id) { dismiss() }
                    default: EmptyView()
                    }
                }
            }
            AlbumFilterToolbar(filter: $filter, albums: detail?.albums ?? [], facetYears: pages.years)
        }
        .overlay {
            if detail == nil {
                DetailPlaceholder(offline: env.connection.state.isConfirmedOffline, error: error) { retry += 1 }
            }
        }
        .alert("Couldn’t refresh", isPresented: Binding(
            get: { detail != nil && error != nil },
            set: { if !$0 { error = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: { Text(error ?? "") }
        .task(id: "\(retry)|\(env.connection.state.isConfirmedOffline)|\(env.catalogRevision)") {
            guard !env.connection.state.isConfirmedOffline else { return }
            switch source {
            case .work(let id) where env.admin.wasRemoved(.works, id: id),
                 .character(let id) where env.admin.wasRemoved(.characters, id: id):
                if detail == nil { dismiss() }
                return
            default: break
            }
            if loadedRevision != env.catalogRevision {
                if loadedRevision < env.admin.lastReloadRevision { pages = AlbumPages() }
                loadedRevision = env.catalogRevision
                await load()
            } else if detail == nil {
                if let initial { detail = initial } else { await load() }
            }
        }
        .refreshable {
            await load()
            pages = AlbumPages()
        }
    }

    private func load() async {
        error = nil
        do {
            let updated = try await fetch()
            try Task.checkCancellation()
            detail = updated
        } catch HoneyBaseAPIError.httpStatus(404, _) where env.adminEnabled && detail != nil {
            // Deleting or merging the parent work can remove this character too.
            dismiss()
        } catch {
            if !TaskCancellation.isCancellation(error) { self.error = error.localizedDescription }
        }
    }
}

struct CatalogTitle: View {
    let name: String
    let aliases: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(name)
                .font(.system(.title, design: .rounded, weight: .bold))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let other = aliases?.trimmingCharacters(in: .whitespacesAndNewlines),
               !other.isEmpty, other != name {
                Text(other)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.82))
                    .lineLimit(2)
            }
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.3), radius: 4, y: 1)
    }
}
