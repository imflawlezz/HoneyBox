import SwiftUI

@main
struct HoneyBoxApp: App {
    @StateObject private var lock = AppLockManager()
    @StateObject private var env = AppEnvironment()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView(env: env)
                .environmentObject(lock)
                .task {
                    await env.bootstrap()
                }
                .onChange(of: scenePhase) { _, phase in
                    env.handleScenePhase(phase)
                }
        }
    }
}

private struct RootView: View {
    @ObservedObject var env: AppEnvironment
    @EnvironmentObject private var lock: AppLockManager

    var body: some View {
        Group {
            if env.urlStore.needsServerSetup {
                NavigationStack {
                    ServerSetupView(env: env, isFirstRun: true)
                }
            } else {
                MainTabView(env: env)
            }
        }
        .overlay {
            if lock.appLockEnabled && !lock.isUnlocked {
                Color.black.ignoresSafeArea()
            }
        }
        .onAppear {
            lock.refreshLockStateForLaunch()
            if lock.appLockEnabled, !lock.isUnlocked {
                Task { await lock.authenticate() }
            }
        }
    }
}
