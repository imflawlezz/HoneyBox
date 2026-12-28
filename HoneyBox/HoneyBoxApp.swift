import SwiftUI

@main
struct HoneyBoxApp: App {
    @StateObject private var connection = ServerConnectionManager(urlStore: ServerURLStore())

    init() {
        // Remove only the local playback positions saved by earlier builds.
        let defaults = UserDefaults.standard
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("playback.v1.") {
            defaults.removeObject(forKey: key)
        }
    }

    var body: some Scene {
        WindowGroup {
            LibraryRoot(connection: connection)
                .id(connection.libraryRevision)
        }
    }
}

private struct LibraryRoot: View {
    @StateObject private var env: AppEnvironment
    @Environment(\.scenePhase) private var scenePhase

    init(connection: ServerConnectionManager) {
        _env = StateObject(wrappedValue: AppEnvironment(connection: connection))
    }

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
        .environment(env.admin)
        .task { await env.bootstrap() }
        .onChange(of: scenePhase) { _, phase in env.handleScenePhase(phase) }
    }
}
