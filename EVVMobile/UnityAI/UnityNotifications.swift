import Foundation
import SwiftUI
import UIKit
import UserNotifications

// UnityNotifications.swift — build 46 (2027-01-01). Unity AI push handling.
//
// The SERVER owns every background job (evv-poc v0.4.901 unity-watches.js):
// agent runs keep going after the app is closed, and APNs pushes arrive for
// run completion, flagged inbox mail and follow-up suggestions. This file only
//   • asks notification permission on launch and registers for APNs,
//   • hands the device token to /ai/me/push-token (see PushRegistration),
//   • turns a tapped notification (cold, warm or foreground) into a deep link
//     to the exact conversation, and suppresses the banner when that
//     conversation is already on screen.
// Push payloads carry fixed, privacy-safe copy plus ids only (t / runId /
// conversationId); nothing here ever reads message content from a push.

struct UnityDeepLink: Equatable {
    enum Kind: String { case run, conversation, test }
    let kind: Kind
    let conversationID: Int?
    let runID: Int?

    init?(userInfo: [AnyHashable: Any]) {
        let t = (userInfo["t"] as? String) ?? ""
        guard let kind = Kind(rawValue: t) else { return nil }
        self.kind = kind
        func int(_ key: String) -> Int? {
            if let s = userInfo[key] as? String { return Int(s) }
            if let n = userInfo[key] as? NSNumber { return n.intValue }
            return nil
        }
        conversationID = int("conversationId")
        runID = int("runId")
        if kind != .test && conversationID == nil && runID == nil { return nil }
    }
}

@MainActor
final class UnityNotificationCenter: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let shared = UnityNotificationCenter()

    /// Set when a notification is tapped; UnityAIRootView consumes it (and
    /// keeps it until the store has booted, so cold starts land correctly).
    @Published var pendingDeepLink: UnityDeepLink?
    @Published var authorization: UNAuthorizationStatus = .notDetermined
    /// Conversation currently on screen — its own pushes are not shown as banners.
    var visibleConversationID: Int?

    private override init() { super.init() }

    /// Must run before the app finishes launching so a cold-start tap is delivered.
    func install() {
        UNUserNotificationCenter.current().delegate = self
        refreshAuthorization()
    }

    func refreshAuthorization() {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            Task { @MainActor in self.authorization = settings.authorizationStatus }
        }
    }

    /// Ask once on launch; re-registers for APNs either way (a later change in
    /// iOS Settings then just works without signing in again).
    func requestAuthorizationAndRegister() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in
            Task { @MainActor in
                self.refreshAuthorization()
                UIApplication.shared.registerForRemoteNotifications()
            }
        }
    }

    func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    // MARK: UNUserNotificationCenterDelegate

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        let info = notification.request.content.userInfo
        Task { @MainActor in
            if let link = UnityDeepLink(userInfo: info), link.kind == .run,
               let cid = link.conversationID, cid == self.visibleConversationID {
                completionHandler([])          // already looking at it
            } else {
                completionHandler([.banner, .list, .sound])
            }
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        Task { @MainActor in
            if let link = UnityDeepLink(userInfo: info) { self.pendingDeepLink = link }
            completionHandler()
        }
    }
}
