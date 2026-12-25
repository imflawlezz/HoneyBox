import SwiftUI

protocol CatalogDetail {
    var name: String { get }
    var albums: [AlbumCard]? { get }
}

extension WorkDetail: CatalogDetail {}
extension CharacterDetail: CatalogDetail {}

struct CatalogDetailPage<Detail: CatalogDetail, Header: View>: View {
    @ObservedObject var env: AppEnvironment
    let fetch: () async throws -> Detail
    @ViewBuilder let header: (Detail, CGFloat) -> Header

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
                            env: env, albums: detail.albums ?? [], width: geo.size.width, filter: filter
                        )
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
            AlbumFilterToolbar(filter: $filter)
        }
        .overlay {
            if detail == nil {
                if let error {
                    ContentUnavailableView {
                        Label("Couldn’t load page", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text(error)
                    } actions: {
                        Button("Try Again") { retry += 1 }
                    }
                } else {
                    ProgressView()
                }
            }
        }
        .alert("Couldn’t refresh", isPresented: Binding(
            get: { detail != nil && error != nil },
            set: { if !$0 { error = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: { Text(error ?? "") }
        .task(id: "\(retry)|\(env.connection.state.isConfirmedOffline)") {
            guard !env.connection.state.isConfirmedOffline else { return }
            if detail == nil { await load() }
        }
        .refreshable { await load() }
    }

    private func load() async {
        error = nil
        do {
            let updated = try await fetch()
            try Task.checkCancellation()
            detail = updated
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
