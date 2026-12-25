import SwiftUI

struct HomeView: View {
    @ObservedObject var env: AppEnvironment
    var onOpenAuthors: () -> Void = {}
    @State private var home: HomeResponse?
    @State private var randomAlbums: [AlbumCard] = []
    @State private var errorMessage: String?
    @State private var isLoading = false
    @State private var isProbing = false
    @State private var isShuffling = false
    @State private var shuffleTick = 0

    private let sectionPadding: CGFloat = 16
    private let rowSpacing: CGFloat = 12

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                authorsRow(home?.authors ?? [])
                albumRow(.latest)
                if let watched = home?.recentlyViewedAlbums, !watched.isEmpty {
                    albumRow(.lastWatched)
                }
                albumRow(.favorites)
                if home != nil {
                    randomRow
                }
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
        let items = home.map(section.albums) ?? []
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

            albumCarousel(items: randomAlbums)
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
                        HomeAlbumLink(env: env, album: album, width: GalleryGridMetrics.homeCardWidth)
                    }
                }
                .padding(.horizontal, sectionPadding)
            }
        }
    }

    private func authorsRow(_ authors: [AuthorSummary]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("Authors", symbol: "person.2.fill", color: .indigo) {
                Button(action: onOpenAuthors) {
                    moreLabel
                }
                .buttonStyle(.plain)
                .accessibilityLabel("More Authors")
            }

            if !authors.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 16) {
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
            let response = try await env.api.home()
            if Task.isCancelled { return }
            home = response
            randomAlbums = response.randomAlbums
            errorMessage = nil
        } catch {
            if TaskCancellation.isCancellation(error) { return }
            // Transport retry is handled inside HoneyBaseAPIClient; surface remaining failures.
            errorMessage = error.localizedDescription
        }
    }

    private func shuffleRandom() async {
        guard !isShuffling else { return }
        isShuffling = true
        defer { isShuffling = false }
        do {
            if env.connection.state.baseURL == nil {
                await env.connection.probeNow(reason: "home-shuffle")
                if Task.isCancelled { return }
            }
            let next = try await env.api.randomAlbums(limit: 20)
            if Task.isCancelled { return }
            withAnimation(.easeInOut(duration: 0.25)) {
                randomAlbums = next
            }
            shuffleTick += 1
        } catch {
            if TaskCancellation.isCancellation(error) { return }
            errorMessage = error.localizedDescription
        }
    }
}
