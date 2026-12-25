import SwiftUI

private enum AppTab: Hashable {
    case home
    case feed
    case authors
    case search
}

struct MainTabView: View {
    @ObservedObject var env: AppEnvironment
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedTab: AppTab = .home
    @State private var keyboardVisible = false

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

            Tab("Artists", systemImage: "person.2.fill", value: .authors) {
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
        .modifier(ConnectionFeedback(connection: env.connection))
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
    }
}
