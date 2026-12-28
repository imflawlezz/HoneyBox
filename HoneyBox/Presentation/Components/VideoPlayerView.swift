import AVFoundation
import SwiftUI

/// Shared looping surface. Controls and gestures belong to the enclosing viewer.
struct VideoPlayerView: View {
    let url: URL?
    let thumbnail: URL?
    let isPaused: Bool
    let isMuted: Bool
    var preloading = false
    var onReady: ((AVPlayer, CGSize) -> Void)? = nil

    @State private var phase: Phase = .loading
    @ObservedObject private var reload = MediaReloadPulse.shared
    @State private var attempt = 0
    @State private var retries = 0
    @State private var position = PlaybackPosition()

    private enum Phase { case loading, ready, failed }

    var body: some View {
        ZStack {
            if phase != .ready, let thumbnail {
                RemoteImageView(url: thumbnail, maxPointSize: 240, contentMode: .fit, showsPlaceholder: false)
            }
            if let url {
                Surface(url: url, paused: isPaused, muted: isMuted, preloading: preloading, position: position) { state, player, size in
                    guard position.player === player else { return }
                    phase = state
                    if state == .ready { onReady?(player, size) }
                    if state == .failed { position.capture(player) }
                }
                .id(Source(url: url, attempt: attempt))
            }
            if url == nil {
                Image(systemName: "wifi.slash").font(.title).foregroundStyle(.secondary)
            } else if phase == .failed {
                Label("Can’t play video", systemImage: "video.slash")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(.black.opacity(0.65), in: Capsule())
            } else if phase == .loading && thumbnail == nil {
                ProgressView().tint(.white)
            }
        }
        .onChange(of: url) {
            retries = 0
            phase = .loading
        }
        .onChange(of: reload.generation) {
            guard phase == .failed else { return }
            retries = 0
            restart()
        }
        .task(id: phase) {
            // A brief outage can end before the reachability monitor notices it.
            guard phase == .failed, retries < 2 else { return }
            try? await Task.sleep(for: .seconds(retries == 0 ? 1 : 4))
            guard !Task.isCancelled, phase == .failed else { return }
            retries += 1
            restart()
        }
    }

    private func restart() {
        phase = .loading
        attempt += 1
    }

    private struct Source: Hashable {
        let url: URL
        let attempt: Int
    }

    /// Scoped to one mounted media page. A route change replaces only the player surface.
    private final class PlaybackPosition {
        weak var player: AVPlayer?
        private var time = CMTime.zero

        func attach(_ next: AVPlayer) -> CMTime {
            if let player { capture(player) }
            player = next
            return time
        }

        func capture(_ source: AVPlayer) {
            guard source === player else { return }
            let current = source.currentTime()
            if current.isNumeric && current.seconds > 0 { time = current }
        }
    }

    private struct Surface: UIViewRepresentable {
        let url: URL
        let paused: Bool
        let muted: Bool
        let preloading: Bool
        let position: PlaybackPosition
        let report: (Phase, AVPlayer, CGSize) -> Void

        func makeUIView(context: Context) -> PlayerView {
            let view = PlayerView()
            view.prepare(url: url, muted: muted, preloading: preloading, position: position, report: report)
            return view
        }

        func updateUIView(_ view: PlayerView, context: Context) {
            view.update(paused: paused, muted: muted, preloading: preloading)
        }

        static func dismantleUIView(_ view: PlayerView, coordinator: ()) {
            view.stop()
        }
    }

    private final class PlayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        private var videoLayer: AVPlayerLayer { layer as! AVPlayerLayer }
        let player = AVQueuePlayer()
        private var looper: AVPlayerLooper?
        private var observers: [NSKeyValueObservation] = []
        private var itemStatus: NSKeyValueObservation?
        private var pendingSeek = CMTime.zero

        private var position: PlaybackPosition?
        private var timeObserver: Any?
        private var preloading = false
        private var prerollStarted = false
        private var paused = true

        func prepare(url: URL, muted: Bool, preloading: Bool, position: PlaybackPosition,
                     report: @escaping (Phase, AVPlayer, CGSize) -> Void) {
            self.position = position
            pendingSeek = position.attach(player)
            self.preloading = preloading
            player.isMuted = muted || preloading
            videoLayer.videoGravity = .resizeAspect
            videoLayer.player = player
            let item = AVPlayerItem(url: url)
            if preloading { item.preferredForwardBufferDuration = 1.5 }
            let loop = AVPlayerLooper(player: player, templateItem: item)
            looper = loop
            // Some transport failures invalidate currentTime before teardown.
            timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 2), queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, !self.preloading, self.pendingSeek == .zero else { return }
                    self.position?.capture(self.player)
                }
            }
            let failed: @Sendable () -> Void = { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, self.looper != nil else { return }
                    report(.failed, self.player, .zero)
                }
            }
            observers = [
                videoLayer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] _, _ in
                    Task { @MainActor [weak self] in
                        guard let self, let loop = self.looper, loop.status != .failed, self.videoLayer.isReadyForDisplay,
                              let item = self.player.currentItem, item.status != .failed else { return }
                        report(.ready, self.player, item.presentationSize)
                    }
                },
                loop.observe(\.status, options: [.initial, .new]) { looper, _ in
                    if looper.status == .failed { failed() }
                },
                player.observe(\.status, options: [.initial, .new]) { [weak self] player, _ in
                    if player.status == .failed { failed() }
                    if player.status == .readyToPlay {
                        Task { @MainActor [weak self] in self?.updatePlayback() }
                    }
                },
                player.observe(\.currentItem, options: [.initial, .new]) { [weak self] _, _ in
                    Task { @MainActor [weak self] in
                        guard let self, self.looper != nil else { return }
                        self.itemStatus = self.player.currentItem?.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
                            if item.status == .failed { failed() }
                            if item.status == .readyToPlay {
                                Task { @MainActor [weak self] in self?.updatePlayback() }
                            }
                        }
                    }
                }
            ]
        }

        func update(paused: Bool, muted: Bool, preloading: Bool) {
            self.paused = paused
            player.isMuted = muted || preloading
            if self.preloading != preloading {
                self.preloading = preloading
                for item in player.items() { item.preferredForwardBufferDuration = preloading ? 1.5 : 0 }
            }
            updatePlayback()
        }

        private func updatePlayback() {
            guard looper != nil else { return }
            if pendingSeek.seconds > 0 {
                guard let item = player.currentItem, item.status == .readyToPlay else { return }
                if !item.duration.isNumeric || pendingSeek < item.duration {
                    player.seek(to: pendingSeek, toleranceBefore: .zero, toleranceAfter: .zero)
                }
                pendingSeek = .zero
            }
            if preloading {
                if player.rate != 0 { player.pause() }
                guard !prerollStarted, player.status == .readyToPlay,
                      player.currentItem?.status == .readyToPlay else { return }
                // Prepare the actual playback queue, without playing audio or advancing time.
                prerollStarted = true
                player.preroll(atRate: 1) { _ in }
                return
            }
            if prerollStarted {
                player.cancelPendingPrerolls()
                prerollStarted = false
            }
            if paused { player.pause() }
            else if player.rate == 0 { player.play() }
        }

        func stop() {
            if pendingSeek == .zero { position?.capture(player) }
            if let timeObserver { player.removeTimeObserver(timeObserver) }
            timeObserver = nil
            position = nil
            if prerollStarted { player.cancelPendingPrerolls() }
            itemStatus = nil
            observers.removeAll()
            player.pause()
            looper?.disableLooping()
            looper = nil
            videoLayer.player = nil
            player.removeAllItems()
        }
    }
}
