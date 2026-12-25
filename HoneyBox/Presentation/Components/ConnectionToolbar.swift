import SwiftUI

private extension EnvironmentValues {
    @Entry var connectionRestored = false
}

// One recovery loop for all tabs, including the full-screen feed.
struct ConnectionFeedback: ViewModifier {
    @ObservedObject var connection: ServerConnectionManager
    @Environment(\.scenePhase) private var scenePhase
    @State private var restored = false

    func body(content: Content) -> some View {
        let offline = connection.state.isConfirmedOffline
        content
            .environment(\.connectionRestored, restored)
            .onChange(of: offline) { wasOffline, isOffline in
                restored = wasOffline && !isOffline && connection.state.baseURL != nil
            }
            .task(id: restored) {
                guard restored else { return }
                try? await Task.sleep(for: .seconds(2.5))
                if !Task.isCancelled { restored = false }
            }
            .task(id: scenePhase == .active && offline) {
                guard scenePhase == .active, offline else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(8))
                    guard !Task.isCancelled, connection.state.isConfirmedOffline else { return }
                    if !connection.isProbing {
                        await connection.probeNow(reason: "offline-recovery")
                    }
                }
            }
    }
}

struct ConnectionToolbar: ToolbarContent {
    @ObservedObject var connection: ServerConnectionManager
    @Environment(\.connectionRestored) private var restored

    var body: some ToolbarContent {
        if connection.state.isConfirmedOffline {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await connection.probeNow(reason: "offline-retry") }
                } label: {
                    Image(systemName: "wifi.slash")
                        .foregroundStyle(.red)
                        .symbolEffect(.pulse, isActive: connection.isProbing)
                }
                .disabled(connection.isProbing)
                .accessibilityLabel("Offline")
                .accessibilityHint("Retry connection")
            }
        } else if restored {
            ToolbarItem(placement: .topBarTrailing) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .accessibilityLabel("Back online")
            }
        }
    }
}
