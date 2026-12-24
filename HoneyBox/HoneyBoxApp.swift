//
//  HoneyBoxApp.swift
//  HoneyBox
//
//  Created by Yahor Artsiomchyk on 06/04/2026.
//

import SwiftUI
import UIKit

@main
struct HoneyBoxApp: App {
    @StateObject private var lock = AppLockManager()
    @State private var env: HoneyBoxEnvironment?
    @State private var bootstrapError: String?

    var body: some Scene {
        WindowGroup {
            Group {
                if let env {
                    MainTabView(env: env)
                        .environmentObject(lock)
                        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
                            env.invalidateImageCaches()
                        }
                } else if let bootstrapError {
                    ContentUnavailableView(
                        "Couldn’t start HoneyBox",
                        systemImage: "exclamationmark.triangle",
                        description: Text(bootstrapError)
                    )
                } else {
                    ProgressView("Starting HoneyBox…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .task {
                guard env == nil, bootstrapError == nil else { return }
                do {
                    lock.refreshLockStateForLaunch()
                    env = try await HoneyBoxEnvironment.bootstrap()
                } catch {
                    bootstrapError = error.localizedDescription
                }
            }
        }
    }
}
