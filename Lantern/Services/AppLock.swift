import SwiftUI
import UIKit
import LocalAuthentication

/// Optional lock: Face ID, Touch ID or the device passcode when Lantern opens or comes back from the
/// background. Off unless switched on in Settings. Nothing is stored; iOS does the checking.
@MainActor
@Observable
final class AppLock {
    static let shared = AppLock()

    private(set) var isLocked = false
    private(set) var lastError: String?
    private var isAuthenticating = false
    private var window: UIWindow?

    var isEnabled: Bool { UserDefaults.standard.bool(forKey: AppSettings.appLockEnabled) }

    /// True when the phone has Face ID, Touch ID or a passcode to check against.
    nonisolated static var isAvailable: Bool {
        var error: NSError?
        return LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: &error)
    }

    /// "Face ID", "Touch ID" or "passcode", for the Settings label.
    nonisolated static var methodName: String {
        let context = LAContext()
        var error: NSError?
        _ = context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error)
        switch context.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        default: return "passcode"
        }
    }

    /// Covers the app. Called when it goes to the background and at launch.
    func lockIfEnabled() {
        guard isEnabled, AppLock.isAvailable, !isLocked else { return }
        isLocked = true
        lastError = nil
        showCover()
    }

    /// Asks iOS to check the owner, then uncovers the app.
    func unlock() async {
        guard isLocked, !isAuthenticating else { return }
        isAuthenticating = true
        defer { isAuthenticating = false }
        if await AppLock.authenticate(reason: "Unlock Lantern") {
            isLocked = false
            lastError = nil
            hideCover()
        } else {
            lastError = "Not unlocked. Try again."
        }
    }

    /// One check, used by Settings before the lock is switched on or off.
    nonisolated static func authenticate(reason: String) async -> Bool {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { return false }
        do {
            return try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
        } catch {
            return false
        }
    }

    // A separate window, so the cover sits above sheets and full-screen covers too.
    private func showCover() {
        guard window == nil,
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        let w = UIWindow(windowScene: scene)
        w.windowLevel = .alert + 1
        let host = UIHostingController(rootView: LockCoverView())
        host.view.backgroundColor = UIColor(Color.ink)
        w.rootViewController = host
        w.isHidden = false
        window = w
    }

    private func hideCover() {
        window?.isHidden = true
        window = nil
    }
}

/// What shows while Lantern is locked. Plain on purpose: a name, one button, and the 911 line.
struct LockCoverView: View {
    @State private var lock = AppLock.shared

    var body: some View {
        ZStack {
            Color.ink.ignoresSafeArea()
            VStack(spacing: 18) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundStyle(Color.glow)
                Text("Lantern is locked")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.white)
                Button {
                    Task { await lock.unlock() }
                } label: {
                    Text("Unlock")
                        .font(.headline)
                        .foregroundStyle(Color.ink)
                        .padding(.horizontal, 36)
                        .padding(.vertical, 12)
                        .background(Color.white, in: Capsule())
                }
                .padding(.top, 6)
                if let message = lock.lastError {
                    Text(message).font(.footnote).foregroundStyle(.white.opacity(0.8))
                }
                Text("In an emergency, call 911.")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.7))
                    .padding(.top, 10)
            }
            .padding(32)
        }
    }
}
