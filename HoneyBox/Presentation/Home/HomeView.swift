import SwiftUI

struct HomeView: View {
    @ObservedObject var env: AppEnvironment
    @State private var home: HomeResponse?
    @State private var errorMessage: String?
    @State private var isLoading = false

    private let sectionPadding: CGFloat = 16
    private let rowSpacing: CGFloat = 12
    private let cardWidth: CGFloat = GalleryGridMetrics.homeCardWidth
    private let tileCorner: CGFloat = GalleryGridMetrics.albumCorner

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if let stats = home?.stats {
                    statsRow(stats)
                }

                albumRow(title: "Latest", items: home?.recentAlbums ?? [])
                albumRow(title: "Favorites", items: home?.favoriteAlbums ?? [])
                authorsRow(home?.authors ?? [])
            }
            .padding(.top, 4)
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
        .refreshable { await load() }
        .task { await load() }
        .overlay {
            if isLoading && home == nil {
                ProgressView()
            }
        }
        .alert("Error", isPresented: Binding(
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
        return HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(mode.displayName)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .honeyGlass(.regular, in: .capsule)
        .fixedSize()
        .accessibilityLabel("Server \(mode.displayName)")
    }

    private func statsRow(_ stats: HomeStats) -> some View {
        HStack(spacing: 12) {
            statChip("Authors", stats.authors)
            statChip("Albums", stats.albums)
            statChip("Media", stats.media)
        }
        .padding(.horizontal, sectionPadding)
    }

    private func statChip(_ title: String, _ value: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value, format: .number.grouping(.automatic))
                .font(.title2.weight(.semibold))
                .monospacedDigit()
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func albumRow(title: String, items: [AlbumCard]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.title3.bold())
                .foregroundStyle(.secondary)
                .padding(.horizontal, sectionPadding)

            if items.isEmpty {
                Color.clear.frame(height: 1)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: rowSpacing) {
                        ForEach(items) { album in
                            NavigationLink {
                                AlbumDetailView(env: env, albumId: album.id)
                            } label: {
                                AlbumCoverTile(
                                    coverURL: env.api.absoluteURL(for: album.coverThumbUrl),
                                    title: album.title,
                                    subtitle: album.author?.name,
                                    cardWidth: cardWidth,
                                    cornerRadius: tileCorner,
                                    showOverlayText: true
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, sectionPadding)
                }
            }
        }
    }

    private func authorsRow(_ authors: [AuthorSummary]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Authors")
                .font(.title3.bold())
                .foregroundStyle(.secondary)
                .padding(.horizontal, sectionPadding)

            if !authors.isEmpty {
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
                                        maxPointSize: 64
                                    )
                                    .frame(width: 64, height: 64)
                                    .clipShape(Circle())
                                    Text(author.name)
                                        .font(.caption.weight(.medium))
                                        .lineLimit(1)
                                        .frame(width: 72)
                                        .foregroundStyle(.primary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, sectionPadding)
                }
            }
        }
    }

    /// Reloads home data. Never treats cancellation as a disconnect, never wipes
    /// existing content on cancel, and only re-probes when there is no active URL
    /// or a real transport error occurs.
    private func load() async {
        isLoading = true
        defer { isLoading = false }

        if env.connection.state.baseURL == nil {
            await env.connection.probeNow(reason: "home")
            if Task.isCancelled { return }
        }

        do {
            home = try await env.api.home()
            errorMessage = nil
        } catch {
            if TaskCancellation.isCancellation(error) { return }

            // Real failure: re-probe fallbacks once, then retry. Keep prior `home`.
            await env.connection.probeNow(reason: "home-retry")
            if Task.isCancelled { return }
            do {
                home = try await env.api.home()
                errorMessage = nil
            } catch {
                if TaskCancellation.isCancellation(error) { return }
                errorMessage = error.localizedDescription
            }
        }
    }
}
