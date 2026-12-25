import SwiftUI

private enum AppTab: Hashable {
    case home
    case feed
    case authors
    case search
}

struct MainTabView: View {
    @ObservedObject var env: AppEnvironment
    @EnvironmentObject private var lock: AppLockManager
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedTab: AppTab = .home
    @State private var keyboardVisible = false
    @State private var hasPromptedThisActiveCycle = false

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab("Home", systemImage: "house.fill", value: .home) {
                NavigationStack {
                    HomeView(env: env, onOpenAuthors: { selectedTab = .authors })
                }
            }

            Tab("Feed", systemImage: "play.square.stack.fill", value: .feed) {
                NavigationStack {
                    FeedView(
                        env: env,
                        isFeedTabActive: selectedTab == .feed,
                        isSceneActive: scenePhase == .active
                    )
                }
            }

            Tab("Authors", systemImage: "person.2.fill", value: .authors) {
                NavigationStack {
                    AuthorsListView(env: env)
                }
            }

            Tab("Search", systemImage: "magnifyingglass", value: .search, role: .search) {
                NavigationStack {
                    SearchView(env: env)
                }
            }
        }
        .tint(.accentColor)
        .simultaneousGesture(
            keyboardVisible
                ? TapGesture().onEnded { KeyboardDismiss.hide() }
                : nil
        )
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            keyboardVisible = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardVisible = false
        }
        .onChange(of: scenePhase) { _, phase in
            env.handleScenePhase(phase)
            guard lock.appLockEnabled else { return }
            switch phase {
            case .active:
                guard !lock.isUnlocked else { return }
                guard !lock.isAuthenticating else { return }
                guard !hasPromptedThisActiveCycle else { return }
                hasPromptedThisActiveCycle = true
                lock.lockNow()
                Task { await lock.authenticate() }
            case .background:
                hasPromptedThisActiveCycle = false
                lock.lockNow()
            case .inactive:
                if !lock.isAuthenticating {
                    hasPromptedThisActiveCycle = false
                    lock.lockNow()
                }
            @unknown default:
                hasPromptedThisActiveCycle = false
                lock.lockNow()
            }
        }
    }
}
