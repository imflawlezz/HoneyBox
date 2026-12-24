import SwiftUI

struct HomeView: View {
    @ObservedObject var env: AppEnvironment
    @State private var home: HomeResponse?
    @State private var errorMessage: String?
    @State private var isLoading = false

    private let sectionPadding: CGFloat = 16
    private let cardWidth: CGFloat = 148
    private let tileCorner: CGFloat = 20

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if let stats = home?.stats {
                    statsRow(stats)
                }

                albumRow(
                    title: "Недавние",
                    items: home?.recentAlbums ?? [],
                    emptyTitle: "Нет альбомов",
                    emptyMessage: "Альбомы появятся после синхронизации на сервере."
                )

                albumRow(
                    title: "Избранное",
                    items: home?.favoriteAlbums ?? [],
                    emptyTitle: "Нет избранного",
                    emptyMessage: "Нажмите сердце на альбоме, чтобы добавить сюда."
                )

                authorsRow(home?.authors ?? [])
            }
            .padding(.horizontal, sectionPadding)
            .padding(.bottom, 8)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("HoneyBox")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                connectionBadge
            }
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    SettingsView(env: env)
                } label: {
                    Image(systemName: "slider.horizontal.2.square")
                }
            }
        }
        .refreshable { await load(forceProbe: true) }
        .task { await load(forceProbe: false) }
        .overlay {
            if isLoading && home == nil {
                ProgressView("Загрузка…")
            }
        }
        .alert("Ошибка", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var connectionBadge: some View {
        let mode = env.connection.state.mode
        let color: Color = {
            switch mode {
            case .lan: return .green
            case .tailscale: return .blue
            case .unknown: return .orange
            case .offline: return .red
            }
        }()
        return HStack(spacing: 4) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(mode.displayName)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
        }
    }

    private func statsRow(_ stats: HomeStats) -> some View {
        HStack(spacing: 12) {
            statChip("Авторы", stats.authors)
            statChip("Альбомы", stats.albums)
            statChip("Медиа", stats.media)
        }
    }

    private func statChip(_ title: String, _ value: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(value)")
                .font(.title2.weight(.semibold))
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func albumRow(
        title: String,
        items: [AlbumCard],
        emptyTitle: String,
        emptyMessage: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.title3.weight(.semibold))

            if items.isEmpty {
                Text(emptyMessage)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(items) { album in
                            NavigationLink {
                                AlbumDetailView(env: env, albumId: album.id)
                            } label: {
                                albumCard(album)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private func albumCard(_ album: AlbumCard) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            RemoteImageView(
                url: env.api.absoluteURL(for: album.coverThumbUrl),
                kind: .thumb,
                maxPixelSize: 400
            )
            .frame(width: cardWidth, height: cardWidth * 1.25)
            .clipShape(RoundedRectangle(cornerRadius: tileCorner, style: .continuous))

            Text(album.title)
                .font(.subheadline.weight(.medium))
                .lineLimit(2)
                .foregroundStyle(.primary)
            if let name = album.author?.name {
                Text(name)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(width: cardWidth, alignment: .leading)
    }

    private func authorsRow(_ authors: [AuthorSummary]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Авторы")
                .font(.title3.weight(.semibold))

            if authors.isEmpty {
                Text("Авторы появятся после синхронизации.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 16) {
                        ForEach(authors) { author in
                            NavigationLink {
                                AuthorDetailView(env: env, authorId: author.id)
                            } label: {
                                VStack(spacing: 8) {
                                    RemoteImageView(
                                        url: env.api.absoluteURL(for: author.avatarUrl),
                                        kind: .avatar,
                                        maxPixelSize: 200
                                    )
                                    .frame(width: 64, height: 64)
                                    .clipShape(Circle())
                                    Text(author.name)
                                        .font(.caption.weight(.medium))
                                        .lineLimit(1)
                                        .frame(width: 72)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private func load(forceProbe: Bool) async {
        isLoading = true
        defer { isLoading = false }
        if forceProbe || env.connection.state.baseURL == nil {
            await env.connection.probeNow(reason: "home-refresh")
        }
        do {
            home = try await env.api.home()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
