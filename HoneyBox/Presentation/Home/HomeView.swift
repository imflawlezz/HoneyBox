import SwiftUI

struct HomeView: View {
    @ObservedObject var env: AppEnvironment
    @State private var home: HomeResponse?
    @State private var errorMessage: String?
    @State private var isLoading = false
    @State private var isProbing = false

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

                albumRow(title: "Latest", systemImage: "clock", items: home?.recentAlbums ?? [])
                albumRow(title: "Favorites", systemImage: "heart.fill", items: home?.favoriteAlbums ?? [])
                authorsRow(home?.authors ?? [])
            }
            .padding(.top, 4)
            .padding(.bottom, 8)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("HoneyBox")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NavigationLink {
                    SettingsView(env: env)
                } label: {
                    Image(systemName: "gearshape")
                }
                .accessibilityLabel("Settings")
            }
            ToolbarItem(placement: .topBarTrailing) {
                connectionStatusButton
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

    /// Compact status control: colored dot only — tap to re-check.
    private var connectionStatusButton: some View {
        let mode = env.connection.state.mode
        let color: Color = {
            switch mode {
            case .lan: return .green
            case .tailscale: return .teal
            case .unknown: return .orange
            case .offline: return .red
            }
        }()

        return Button {
            Task {
                isProbing = true
                _ = await env.connection.probeNow(reason: "home-status")
                isProbing = false
            }
        } label: {
            ZStack {
                Circle()
                    .fill(color.opacity(0.22))
                    .frame(width: 28, height: 28)
                if isProbing {
                    ProgressView()
                        .controlSize(.mini)
                } else {
                    Circle()
                        .fill(color)
                        .frame(width: 10, height: 10)
                }
            }
            .honeyGlass(.regular, in: .circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Server \(mode.displayName)")
        .accessibilityHint("Double tap to re-check connection")
    }

    private func statsRow(_ stats: HomeStats) -> some View {
        HStack(spacing: 12) {
            statChip("Authors", stats.authors, systemImage: "person.2.fill")
            statChip("Albums", stats.albums, systemImage: "rectangle.stack.fill")
            statChip("Media", stats.media, systemImage: "photo.fill")
        }
        .padding(.horizontal, sectionPadding)
    }

    private func statChip(_ title: String, _ value: Int, systemImage: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(value, format: .number.grouping(.automatic))
                    .font(.title2.weight(.semibold))
                    .monospacedDigit()
            }
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func albumRow(title: String, systemImage: String, items: [AlbumCard]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: systemImage)
                .font(.title3.bold())
                .foregroundStyle(.secondary)
                .labelStyle(.titleAndIcon)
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
            Label("Authors", systemImage: "person.2.fill")
                .font(.title3.bold())
                .foregroundStyle(.secondary)
                .labelStyle(.titleAndIcon)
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
