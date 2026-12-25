import SwiftUI

@main
struct HoneyBoxApp: App {
    @StateObject private var env = AppEnvironment()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            Group {
                if env.urlStore.needsServerSetup {
                    NavigationStack {
                        ServerSetupView(env: env, isFirstRun: true)
                    }
                } else {
                    MainTabView(env: env)
                }
            }
            .task { await env.bootstrap() }
            .onChange(of: scenePhase) { _, phase in
                env.handleScenePhase(phase)
            }
        }
    }
}
