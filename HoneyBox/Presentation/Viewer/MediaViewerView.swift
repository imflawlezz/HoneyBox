import AVFoundation
import SwiftUI

struct MediaViewerView: View {
    @ObservedObject var env: AppEnvironment
    let album: AlbumDetail
    let onDismiss: (Int) -> Void

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var index: Int
    @State private var adminTools = AdminAlbumTools()
    @AppStorage(AppPreferences.nextEdge) private var nextEdge: NextEdge = .right
    @AppStorage(AppPreferences.viewerLoop) private var loop = false
    @AppStorage(AppPreferences.keepAwake) private var keepAwake = true
    @State private var isMuted: Bool
    @State private var paused = false
    @State private var showingGrid = false
    @State private var player: AVPlayer?
    @State private var animatedIDs = Set<Int>()
    @State private var zoomMode: ViewerZoomMode
    @State private var landscape = false
    @State private var chromeVisible = true
    @State private var errorMessage: String?

    init(
        env: AppEnvironment, album: AlbumDetail, startIndex: Int,
        onDismiss: @escaping (Int) -> Void
    ) {
        self.env = env
        self.album = album
        _isMuted = State(initialValue: UserDefaults.standard.bool(forKey: AppPreferences.viewerMuted))
        _zoomMode = State(initialValue: UserDefaults.standard.bool(forKey: AppPreferences.fillScreen) ? .fill : .fit)
        self.onDismiss = onDismiss
        _index = State(initialValue: min(max(0, startIndex), max(0, album.mediaItems.count - 1)))
    }

    private var current: MediaItem? {
        album.mediaItems.indices.contains(index) ? album.mediaItems[index] : nil
    }

    private var isFavorite: Bool { env.isFavorite(album) }

    private var isVideo: Bool { current?.isVideo == true }
    private var showBottomBar: Bool { chromeVisible && isVideo && !landscape }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                pages.ignoresSafeArea()
                if chromeVisible && isVideo {
                    videoControls
                        .padding(.horizontal, 18)
                        .padding(.bottom, landscape ? 5 : 10)
                        .transition(.opacity)
                }
            }
            .background(.black)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { controls }
            .toolbarBackground(.hidden, for: .navigationBar, .bottomBar)
            .toolbar(chromeVisible ? .visible : .hidden, for: .navigationBar)
            .toolbar(showBottomBar ? .visible : .hidden, for: .bottomBar)
        }
        .modifier(AdminViewerControls(env: env, tools: adminTools, close: close))
        .onGeometryChange(for: Bool.self) { $0.size.width > $0.size.height } action: { landscape = $0 }
        .preferredColorScheme(.dark)
        .statusBarHidden(!chromeVisible)
        .persistentSystemOverlays(chromeVisible ? .automatic : .hidden)
        .onAppear { ScreenIdleTimer.setDisabled(keepAwake) }
        .sheet(isPresented: $showingGrid) {
            ViewerGrid(env: env, items: album.mediaItems, current: index) { target in
                index = target
                showingGrid = false
            }
        }
        .onDisappear { ScreenIdleTimer.setDisabled(false) }
        .onChange(of: index) {
            player = nil
            paused = false
            if zoomMode == .free { zoomMode = .fit }
        }
        .onChange(of: env.api.baseURL) { player = nil }
        .alert("HoneyBox", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: { Text(errorMessage ?? "") }
    }

    private func close() {
        paused = true
        player?.pause()
        onDismiss(index)
    }

    private var pages: some View {
        let suspendPlayback = paused || showingGrid || scenePhase != .active
            || (env.adminEnabled && (adminTools.deletion != nil || adminTools.action.running))
        let baseURL = env.api.baseURL
        let selected = index
        let edgeTapsEnabled = nextEdge != .off && album.mediaItems.count > 1
        return FeedPagingScrollView(
            axis: .horizontal, pageCount: album.mediaItems.count,
            currentIndex: $index, allowsPaging: zoomMode != .free, loops: loop
        ) { [zoomMode, isMuted] position in
            let media = album.mediaItems[position]
            ViewerPage(
                media: media,
                url: baseURL.flatMap { RelativeURLResolver.resolve(media.originalPath, against: $0) },
                displayURL: baseURL.flatMap { RelativeURLResolver.resolve(media.feedPath, against: $0) },
                thumbnail: baseURL.flatMap { RelativeURLResolver.resolve(media.thumbnailPath, against: $0) },
                active: position == selected, paused: suspendPlayback, muted: isMuted,
                zoomMode: position != selected && zoomMode == .free ? .fit : zoomMode,
                edgeTapsEnabled: edgeTapsEnabled,
                onDismiss: close,
                onTap: { if index == position { handleTap($0) } },
                onZoom: { if index == position { self.zoomMode = $0 } },
                onAnimation: { animatedIDs.insert(media.id) },
                onVideo: { if index == position { player = $0 } }
            )
            .id(media.id)
        }
    }

    @ToolbarContentBuilder
    private var controls: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button("Close", systemImage: "xmark", action: close)
        }
        if let current, animatedIDs.contains(current.id) {
            ToolbarSpacer(.fixed, placement: .topBarLeading)
            ToolbarItem(placement: .topBarLeading) { playButton }
        }
        ToolbarItem(placement: .principal) {
            Button {
                showingGrid = true
            } label: {
                Text("\(index + 1) / \(album.mediaItems.count)")
                    .font(.system(.subheadline, design: .rounded, weight: .semibold).monospacedDigit())
                    .lineLimit(1)
                    .padding(.horizontal, landscape ? 12 : 15)
                    .frame(height: landscape ? 30 : 36)
                    .glassEffect(.regular, in: .capsule)
            }
            .buttonStyle(.plain)
            .disabled(album.mediaItems.count < 2)
            .accessibilityHint("Show gallery")
            .accessibilityLabel("Item \(index + 1) of \(album.mediaItems.count)")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: step(by: 1)
                case .decrement: step(by: -1)
                default: break
                }
            }
        }
        .sharedBackgroundVisibility(.hidden)
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button(zoomMode == .fit ? "Fill screen" : "Fit to screen",
                   systemImage: zoomMode == .fit ? "arrow.up.left.and.arrow.down.right" : "arrow.down.right.and.arrow.up.left") {
                zoomMode = zoomMode.toggled
            }
            Button {
                Task { await toggleFavorite() }
            } label: {
                Image(systemName: isFavorite ? "heart.fill" : "heart")
                    .foregroundStyle(isFavorite ? .red : .white)
                    .symbolEffect(.bounce, value: isFavorite)
            }
            .disabled(env.pendingFavorites.contains(album.id))
            .accessibilityLabel(isFavorite ? "Remove album from favorites" : "Add album to favorites")
            if env.adminEnabled, let current {
                Menu("Manage File", systemImage: "ellipsis") {
                    AdminMediaActions(store: env.admin, tools: adminTools, album: album, mediaId: current.id,
                                      isCover: (adminTools.updatedCover ?? album.coverMediaId) == current.id)
                }
            }
        }
        if isVideo && !landscape {
            ToolbarSpacer(.flexible, placement: .bottomBar)
            ToolbarItemGroup(placement: .bottomBar) {
                transportButtons
                muteButton
            }
            ToolbarSpacer(.flexible, placement: .bottomBar)
        }
    }

    @ViewBuilder
    private var videoControls: some View {
        if landscape {
            HStack(spacing: 2) {
                transportButtons
                if let player {
                    VideoTimeline(player: player, paused: $paused)
                        .id(ObjectIdentifier(player))
                }
                muteButton
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .glassEffect(.regular, in: .capsule)
        } else if let player {
            VideoTimeline(player: player, paused: $paused)
                .id(ObjectIdentifier(player))
                .glassEffect(.regular, in: .capsule)
        }
    }

    @ViewBuilder
    private var transportButtons: some View {
        control("Back 10 seconds", "gobackward.10") { skip(-10) }
            .disabled(player == nil)
        playButton
        control("Forward 10 seconds", "goforward.10") { skip(10) }
            .disabled(player == nil)
    }

    private var playButton: some View {
        control(paused ? "Play" : "Pause", paused ? "play.fill" : "pause.fill") { paused.toggle() }
    }

    private var muteButton: some View {
        control(isMuted ? "Unmute" : "Mute", isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill") {
            isMuted.toggle()
        }
    }

    private func control(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(title)
    }

    private func skip(_ seconds: Double) {
        guard let player, let duration = player.currentItem?.duration.seconds,
              duration.isFinite, duration > 0 else { return }
        let position = max(0, min(duration, player.currentTime().seconds + seconds))
        player.seek(to: CMTime(seconds: position, preferredTimescale: 600))
    }

    private func handleTap(_ edge: NextEdge?) {
        guard let edge, nextEdge != .off, album.mediaItems.count > 1 else {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) { chromeVisible.toggle() }
            return
        }
        step(by: edge == nextEdge ? 1 : -1)
    }

    private func step(by delta: Int) {
        let count = album.mediaItems.count
        guard count > 1 else { return }
        let target = index + delta
        if loop {
            index = (target + count) % count
        } else if album.mediaItems.indices.contains(target) {
            index = target
        }
    }

    private func toggleFavorite() async {
        do {
            try await env.toggleFavorite(album)
        } catch {
            if !TaskCancellation.isCancellation(error) { errorMessage = "Couldn’t update favorites." }
        }
    }
}
