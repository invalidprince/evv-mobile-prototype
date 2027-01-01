import UIKit
import UserNotifications

// PushRegistration.swift — build 115 (Todoist 6hjxG9X3F2846Q3q, Nick #evv
// 2026-10-13): "Every place the system sends an SMS/text today should also send
// an iOS push notification."
//
// The SERVER does the mirroring (evv-poc v0.4.702 push.js: punch alerts, eMAR
// alerts + watchdog manager text, weekly digest). This file only gets an APNs
// device token and hands it to the server for the SIGNED-IN staff member:
//
//   • after a real server sign-in (never in demo mode): ask notification
//     permission (same prompt the local reminders already use, so most phones
//     have answered it) → registerForRemoteNotifications → POST
//     /api/me/push-token { token, environment, bundleId }.
//   • on sign-out: POST /api/me/push-token/remove with the OUTGOING session's
//     bearer, so the next person to sign in on this phone does not receive the
//     previous user's alerts (the server also re-assigns a token on register).
//
// Foreground presentation is handled by NoteReminderCenter (the
// UNUserNotificationCenter delegate already shows banners in the foreground).

final class PushAppDelegate: NSObject, UIApplicationDelegate {
    #if UNITY_AI
    /// Unity AI (build 46): install the notification delegate before launch
    /// finishes so a tapped push on a cold start is delivered as a deep link.
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UnityNotificationCenter.shared.install()
        return true
    }
    #endif

    func application(_ application: UIApplication,
                     didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        let hex = deviceToken.map { String(format: "%02x", $0) }.joined()
        Task { @MainActor in PushRegistration.shared.didReceive(token: hex) }
    }

    func application(_ application: UIApplication,
                     didFailToRegisterForRemoteNotificationsWithError error: Error) {
        DiagnosticLogger.shared.logAPI("Push registration failed: \(error.localizedDescription)")
    }
}

@MainActor
final class PushRegistration {
    static let shared = PushRegistration()

    private(set) var deviceToken: String?
    private var signedIn = false
    private var uploadedFor: String?

    /// APNs environment the token belongs to. Debug builds from Xcode use the
    /// development (sandbox) gateway; TestFlight/App Store builds production.
    static var apnsEnvironment: String {
        #if DEBUG
        return "sandbox"
        #else
        return "production"
        #endif
    }

    private init() {}

    /// Call after a successful SERVER sign-in (not demo mode).
    func didSignIn() {
        signedIn = true
        uploadedFor = nil
        // APNs registration does not need alert permission, so register either
        // way: a user who later turns notifications on in Settings is covered
        // without signing in again.
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in
            DispatchQueue.main.async { UIApplication.shared.registerForRemoteNotifications() }
        }
        uploadIfReady()
    }

    /// App came to the foreground: retry a failed upload (offline at sign-in)
    /// and refresh the token (APNs can rotate it). No-op when signed out.
    func sceneBecameActive() {
        guard signedIn else { return }
        UIApplication.shared.registerForRemoteNotifications()
        uploadIfReady()
    }

    func didReceive(token: String) {
        deviceToken = token
        uploadIfReady()
    }

    /// Call from sign-out BEFORE the session token is dropped. Fire-and-forget:
    /// sign-out never waits on the network.
    func didSignOut(bearer: String?) {
        signedIn = false
        uploadedFor = nil
        #if UNITY_AI
        // Unity AI: UnityAIRootView awaits unregisterUnityDevice() BEFORE the
        // web session is reset, so nothing to do with the staff bearer here.
        _ = bearer
        #else
        guard let token = deviceToken, let bearer = bearer, !bearer.isEmpty else { return }
        Task { await APIClient.shared.removePushToken(token, bearer: bearer) }
        #endif
    }

    #if UNITY_AI
    /// Sign-out (Unity AI): drop this device from the user's push list while
    /// the dashboard session is still valid. Best effort, bounded by the
    /// request timeout; the server also re-homes a token on the next register.
    func unregisterUnityDevice() async {
        guard let token = deviceToken else { return }
        signedIn = false
        uploadedFor = nil
        try? await UnityAIClient().removePushToken(token)
    }
    #endif

    private func uploadIfReady() {
        guard signedIn, let token = deviceToken, uploadedFor != token else { return }
        uploadedFor = token
        let bundle = Bundle.main.bundleIdentifier ?? ""
        Task {
            do {
                #if UNITY_AI
                // Unity AI (build 46): the assistant's pushes are keyed by the
                // Unity (Google SSO) user on the dashboard session, not the
                // staff id — register with /ai/me/push-token. TestFlight builds
                // report "production" (Release) even though the app record is
                // the staging one; the server picks the APNs host from this.
                try await UnityAIClient().registerPushToken(token, environment: Self.apnsEnvironment, bundleId: bundle)
                #else
                try await APIClient.shared.registerPushToken(token, environment: Self.apnsEnvironment, bundleId: bundle)
                #endif
            } catch {
                await MainActor.run { if self.uploadedFor == token { self.uploadedFor = nil } }
                DiagnosticLogger.shared.logAPI("Push token upload failed: \(error.localizedDescription)")
            }
        }
    }
}
