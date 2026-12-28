import Foundation

enum AppPreferences {
    static let nextEdge = "honeybox.viewer.nextEdge"
    static let fillScreen = "honeybox.viewer.fill"
    static let viewerMuted = "honeybox.viewer.muted"
    static let viewerLoop = "honeybox.viewer.loop"
    static let keepAwake = "honeybox.viewer.keepAwake"
    static let feedMuted = "honeybox.feed.muted"
    static let feedLoop = "honeybox.feed.loop"
    static let feedAhead = "honeybox.feed.preload"
    static let artistSort = "honeybox.library.artistSort"
    static let albumSort = "honeybox.library.albumSort"
    static let listMode = "honeybox.library.listMode"
    static let adminEnabled = "honeybox.library.adminEnabled"
    static let instantDelete = "honeybox.admin.instantDelete"
}

enum NextEdge: String, CaseIterable {
    case left, right, off
}
