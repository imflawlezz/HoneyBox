import AVKit
import SwiftUI

struct VideoPlayerView: View {
    let url: URL
    var isActive: Bool = true
    @Binding var isMuted: Bool

    @State private var player: AVPlayer?

    var body: some View {
        ZStack {
            if let player {
                VideoPlayer(player: player)
                    .disabled(true)
            } else {
                ProgressView()
            }
        }
        .onAppear { setup() }
        .onDisappear { tearDown() }
        .onChange(of: isActive) { _, active in
            if active {
                player?.play()
            } else {
                player?.pause()
            }
        }
        .onChange(of: isMuted) { _, muted in
            player?.isMuted = muted
        }
    }

    private func setup() {
        let item = AVPlayerItem(url: url)
        let av = AVPlayer(playerItem: item)
        av.isMuted = isMuted
        player = av
        if isActive {
            av.play()
        }
    }

    private func tearDown() {
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
    }
}
