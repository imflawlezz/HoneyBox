import AVFoundation
import SwiftUI

/// Observe time only while the controls are visible, keeping ticks out of the pager.
struct VideoTimeline: View {
    let player: AVPlayer
    @Binding var paused: Bool
    @State private var observer: Any?
    @State private var position: Double = 0
    @State private var duration: Double = 0
    @State private var scrubbing = false
    @State private var resumeAfterScrub = false

    var body: some View {
        VStack(spacing: 0) {
            if duration > 0 {
                HStack(spacing: 12) {
                    Text(timestamp(position))
                    Slider(value: Binding(get: { position }, set: preview),
                           in: 0...duration, onEditingChanged: edit)
                        .controlSize(.small)
                        .tint(.white)
                        .accessibilityLabel("Playback position")
                        .accessibilityValue(timestamp(position))
                    Text(timestamp(duration))
                }
                .font(.system(.caption, design: .rounded, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .frame(maxWidth: 540, minHeight: 46)
            } else {
                Color.clear.frame(height: 0)
            }
        }
        .onAppear {
            guard observer == nil else { return }
            update(player.currentTime())
            observer = player.addPeriodicTimeObserver(
                forInterval: CMTime(seconds: 0.2, preferredTimescale: 600), queue: .main
            ) { time in
                MainActor.assumeIsolated { update(time) }
            }
        }
        .onDisappear {
            if let observer { player.removeTimeObserver(observer) }
            observer = nil
            if scrubbing && resumeAfterScrub { paused = false }
        }
    }

    private func update(_ time: CMTime) {
        guard !scrubbing, time.isNumeric, let length = player.currentItem?.duration.seconds,
              length.isFinite, length > 0 else { return }
        duration = length
        position = min(length, max(0, time.seconds))
    }

    private func edit(_ editing: Bool) {
        scrubbing = editing
        if editing {
            resumeAfterScrub = !paused
            paused = true
        } else {
            let time = CMTime(seconds: position, preferredTimescale: 600)
            player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
            if resumeAfterScrub { paused = false }
        }
    }

    private func preview(_ seconds: Double) {
        position = seconds
        let tolerance = CMTime(seconds: 0.15, preferredTimescale: 600)
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600),
                    toleranceBefore: tolerance, toleranceAfter: tolerance)
    }

    private func timestamp(_ seconds: Double) -> String {
        Duration.seconds(seconds.rounded(.down)).formatted(.time(pattern: duration >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }
}
