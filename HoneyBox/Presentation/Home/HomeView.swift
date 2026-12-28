import SwiftUI

struct HomeView: View {
    @ObservedObject var env: AppEnvironment
    var onOpenAuthors: () -> Void = {}
    @State private var home: HomeResponse?
    @State private var errorMessage: String?
    @State private var isLoading = false
    @State private var isShuffling = false
    @State private var shuffleTick = 0

    private let sectionPadding: CGFloat = 16
    private let rowSpacing: CGFloat = 12

    var body: some View {
        let offline = env.connection.state.isConfirmedOffline
        ZStack {
            if offline {
                unavailable(offline: true)
            } else if let home {
                library(home)
            } else if errorMessage != nil && !isLoading {
                unavailable(offline: false)
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
        .navigationTitle("HoneyBox")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ConnectionToolbar(connection: env.connection)
            ToolbarItem(placement: .topBarLeading) {
                NavigationLink {
                    HomeMenu(env: env, home: home)
                } label: {
                    Image(systemName: "line.3.horizontal")
                        .foregroundStyle(.primary)
                }
                .accessibilityLabel("Menu")
            }
        }
        .task(id: "\(offline)-\(env.catalogRevision)") {
            errorMessage = nil
            if !offline { await load() }
        }
        .alert("Couldn’t update library", isPresented: Binding(
            get: { !offline && home != nil && errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func unavailable(offline: Bool) -> some View {
        ContentUnavailableView {
            VStack(spacing: 18) {
                Image(systemName: offline ? "wifi.slash" : "photo.on.rectangle.angled")
                    .font(.system(size: 36, weight: .medium))
                    .foregroundStyle(.indigo)
                    .frame(width: 86, height: 86)
                    .background(.indigo.opacity(0.12), in: Circle())
                    .accessibilityHidden(true)
                Text(offline ? "You’re offline" : "Library unavailable")
                    .font(.system(.title2, design: .rounded, weight: .bold))
            }
        } description: {
            Text(offline
                 ? "Your library will appear when HoneyBase reconnects."
                 : "We couldn’t load your library. Try again in a moment.")
                .frame(maxWidth: 280)
        } actions: {
            Button {
                Task {
                    if offline {
                        await env.connection.probeNow(reason: "home-retry")
                    } else {
                        await load()
                    }
                }
            } label: {
                Label("Try Again", systemImage: "arrow.clockwise")
                    .font(.headline)
            }
            .buttonStyle(.glass)
            .controlSize(.large)
            .disabled(offline ? env.connection.isProbing : isLoading)
        }
    }

    private func library(_ home: HomeResponse) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if !home.authors.isEmpty { authorsRow(home.authors) }
                if !home.recentAlbums.isEmpty { albumRow(.latest) }
                if !home.recentlyViewedAlbums.isEmpty { albumRow(.lastWatched) }
                if !home.favoriteAlbums.isEmpty { albumRow(.favorites) }
                if !env.homeRandomAlbums.isEmpty { randomRow }
            }
            .padding(.top, 4)
            .padding(.bottom, 8)
        }
        .refreshable { await load() }
        .overlay {
            if home.authors.isEmpty && home.recentAlbums.isEmpty &&
                home.recentlyViewedAlbums.isEmpty && home.favoriteAlbums.isEmpty &&
                env.homeRandomAlbums.isEmpty {
                EmptyStateView(
                    title: "No albums yet",
                    message: "Albums added to HoneyBase will appear here.",
                    systemImage: "photo.on.rectangle"
                )
                .allowsHitTesting(false)
            }
        }
    }

    private func sectionHeader<More: View>(
        _ title: String, symbol: String, color: Color,
        @ViewBuilder more: () -> More
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(color)
                .frame(width: 34, height: 34)
                .background(color.opacity(0.13), in: Circle())
                .accessibilityHidden(true)
            Text(title)
                .font(.system(.title2, design: .rounded, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            more()
        }
        .padding(.horizontal, sectionPadding)
    }

    private var moreLabel: some View {
        HStack(spacing: 4) {
            Text("More")
            Image(systemName: "chevron.forward")
                .font(.caption2.bold())
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.tint)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }

    private func albumRow(_ section: HomeAlbumSection) -> some View {
        let items = env.admin.remainingAlbums(home.map(section.albums) ?? [])
        return VStack(alignment: .leading, spacing: 8) {
            sectionHeader(
                section.rawValue, symbol: section.symbol, color: section.color
            ) {
                NavigationLink {
                    HomeAlbumsView(env: env, section: section, preview: items)
                } label: {
                    moreLabel
                }
                .buttonStyle(.plain)
                .accessibilityLabel("More \(section.rawValue)")
            }

            albumCarousel(items: items)
        }
    }

    private var randomRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: HomeAlbumSection.random.symbol)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(HomeAlbumSection.random.color)
                    .frame(width: 34, height: 34)
                    .background(HomeAlbumSection.random.color.opacity(0.13), in: Circle())
                    .accessibilityHidden(true)
                Text(HomeAlbumSection.random.rawValue)
                    .font(.system(.title2, design: .rounded, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button {
                    Task { await shuffleRandom() }
                } label: {
                    HStack(spacing: 4) {
                        Text("Shuffle")
                        Image(systemName: "dice")
                            .font(.caption2.bold())
                            .symbolEffect(.pulse, isActive: isShuffling)
                            .symbolEffect(.bounce, value: shuffleTick)
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.tint)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isShuffling)
                .accessibilityLabel("Shuffle random albums")
            }
            .padding(.horizontal, sectionPadding)

            albumCarousel(items: env.homeRandomAlbums)
        }
    }

    @ViewBuilder
    private func albumCarousel(items: [AlbumCard]) -> some View {
        if items.isEmpty {
            Color.clear.frame(height: 1)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: rowSpacing) {
                    ForEach(items) { album in
                        AlbumCoverLink(env: env, album: album, width: GalleryGridMetrics.homeCardWidth)
                    }
                }
                .padding(.horizontal, sectionPadding)
            }
        }
    }

    private func authorsRow(_ authors: [AuthorSummary]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("Artists", symbol: "person.2.fill", color: .indigo) {
                Button(action: onOpenAuthors) {
                    moreLabel
                }
                .buttonStyle(.plain)
                .accessibilityLabel("More Artists")
            }

            if !authors.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 16) {
                        ForEach(authors) { author in
                            NavigationLink {
                                AuthorDetailView(env: env, authorId: author.id, summary: author)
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
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }

        if env.connection.state.baseURL == nil {
            await env.connection.probeNow(reason: "home")
            if Task.isCancelled || env.connection.state.baseURL == nil { return }
        }

        do {
            let response = try await env.api.home()
            if Task.isCancelled { return }
            home = response
            env.seedHomeRandomAlbumsIfNeeded(response.randomAlbums)
            errorMessage = nil
        } catch {
            if TaskCancellation.isCancellation(error) { return }
            if !env.connection.state.isConfirmedOffline { errorMessage = error.localizedDescription }
        }
    }

    private func shuffleRandom() async {
        guard !isShuffling else { return }
        isShuffling = true
        defer { isShuffling = false }
        do {
            if env.connection.state.baseURL == nil {
                await env.connection.probeNow(reason: "home-shuffle")
                if Task.isCancelled || env.connection.state.baseURL == nil { return }
            }
            let next = try await env.api.randomAlbums(limit: 20)
            if Task.isCancelled { return }
            withAnimation(.easeInOut(duration: 0.25)) {
                env.replaceHomeRandomAlbums(next)
            }
            shuffleTick += 1
        } catch {
            if TaskCancellation.isCancellation(error) { return }
            if !env.connection.state.isConfirmedOffline { errorMessage = error.localizedDescription }
        }
    }
}
