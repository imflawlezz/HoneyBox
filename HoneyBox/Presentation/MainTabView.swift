import SwiftUI

struct MainTabView: View {
    @ObservedObject var env: AppEnvironment
    @EnvironmentObject private var lock: AppLockManager
    @Environment(\.scenePhase) private var scenePhase
    @State private var keyboardVisible = false
    @State private var hasPromptedThisActiveCycle = false

    var body: some View {
        TabView {
            NavigationStack {
                HomeView(env: env)
            }
            .tabItem {
                Label("Главная", systemImage: "house.fill")
            }

            NavigationStack {
                FeedView(env: env)
            }
            .tabItem {
                Label("Фид", systemImage: "play.square.stack.fill")
            }

            NavigationStack {
                AuthorsListView(env: env)
            }
            .tabItem {
                Label("Авторы", systemImage: "person.2.fill")
            }

            NavigationStack {
                SearchView(env: env)
            }
            .tabItem {
                Label("Поиск", systemImage: "magnifyingglass")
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
