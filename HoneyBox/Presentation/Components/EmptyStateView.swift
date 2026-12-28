import SwiftUI

struct EmptyStateView: View {
    let title: String
    let message: String
    var systemImage: String = "tray"

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: systemImage)
        } description: {
            Text(message)
        }
    }
}

struct DetailPlaceholder: View {
    let offline: Bool
    let error: String?
    let retry: () -> Void

    var body: some View {
        if offline {
            EmptyStateView(
                title: "You’re offline",
                message: "This page will reload when you reconnect.",
                systemImage: "wifi.slash"
            )
        } else if let error {
            ContentUnavailableView {
                Label("Couldn’t load page", systemImage: "wifi.exclamationmark")
            } description: {
                Text(error)
            } actions: {
                Button("Try Again", action: retry)
            }
        } else {
            ProgressView()
        }
    }
}
