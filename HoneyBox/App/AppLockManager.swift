import Combine
import LocalAuthentication
import SwiftUI

@MainActor
final class AppLockManager: ObservableObject {
    private static let enabledKey = "honeybox.appLock.enabled"

    @Published var appLockEnabled: Bool {
        didSet { UserDefaults.standard.set(appLockEnabled, forKey: Self.enabledKey) }
    }

    @Published private(set) var isUnlocked: Bool = true
    @Published private(set) var isAuthenticating: Bool = false

    init() {
        appLockEnabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
        isUnlocked = !appLockEnabled
    }

    func refreshLockStateForLaunch() {
        if appLockEnabled {
            isUnlocked = false
        } else {
            isUnlocked = true
        }
    }

    func lockNow() {
        guard appLockEnabled else {
            isUnlocked = true
            return
        }
        isUnlocked = false
    }

    func authenticate() async {
        guard appLockEnabled else {
            isUnlocked = true
            return
        }
        guard !isAuthenticating else { return }
        isAuthenticating = true
        defer { isAuthenticating = false }

        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            isUnlocked = true
            return
        }

        do {
            let ok = try await context.evaluatePolicy(
                .deviceOwnerAuthentication,
                localizedReason: "Unlock HoneyBox"
            )
            isUnlocked = ok
        } catch {
            isUnlocked = false
        }
    }
}
