import UIKit
import UserNotifications

/// Bridges the two APNs callbacks that only exist on `UIApplicationDelegate`
/// (SwiftUI's `App` protocol has no equivalent) into `PushTokenService`, and
/// (via the `UNUserNotificationCenterDelegate` extension below) controls
/// foreground presentation + tap routing for both remote and local
/// (`ReminderService`) notifications. Wired in via `@UIApplicationDelegateAdaptor`
/// in `StealthStartupApp`.
///
/// Registration itself (`UIApplication.shared.registerForRemoteNotifications()`)
/// is triggered from `StealthStartupApp`'s launch `.task`, alongside the
/// existing local-reminder authorization request — both share the same
/// `UNUserNotificationCenter` permission prompt, so there's no separate
/// APNs-specific alert shown to the user.
final class PushNotificationAppDelegate: NSObject, UIApplicationDelegate {

    /// Handed in from `StealthStartupApp`'s launch `.task` right after both
    /// this delegate and `AppRouter` exist — `AppRouter` is a SwiftUI
    /// `@StateObject`, so it isn't available at this class's own init time,
    /// only once the App's body has started running. Used by
    /// `UNUserNotificationCenterDelegate`'s `didReceive response:` (see
    /// extension below) to route a tapped push notification.
    weak var router: AppRouter?

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        Task {
            try? await PushTokenService().registerDeviceToken(deviceToken)
        }
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        // Expected on the Simulator (no APNs support) and non-fatal on
        // device (e.g. no network at launch) — the reminder/local-notification
        // path above already degrades gracefully without a token, so this
        // is intentionally silent rather than surfaced to the user.
    }

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }
}

// MARK: - UNUserNotificationCenterDelegate

extension PushNotificationAppDelegate: UNUserNotificationCenterDelegate {

    /// Without this, iOS's default behavior silently drops a remote/local
    /// notification's banner while the app is in the foreground — opting
    /// into `.banner`/`.sound`/`.list` here makes a foreground push look the
    /// same as a background one.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .list])
    }

    /// Fires when the user taps a delivered notification (foreground,
    /// background, or from a cold start). `userInfo` carries the custom
    /// top-level keys `send-push/index.ts`'s `pushToDevice` sets alongside
    /// `aps` — `notification_type`/`metadata`, the same shape
    /// `NotificationFeedEntry` decodes for the in-app feed (see
    /// `Models/AppNotification.swift`). `game_id`-carrying types (gameWon,
    /// gameInvite, gameInviteAccepted, friendPositionChange — see
    /// `NotificationCenterView.route(_:)`) deep-link straight to that game
    /// via the existing `AppRouter.showGame`; everything else opens the
    /// Notification Center sheet, matching that same view's fallback route.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        defer { completionHandler() }

        let userInfo = response.notification.request.content.userInfo
        let metadata = userInfo["metadata"] as? [String: Any]
        if let gameIDString = metadata?["game_id"] as? String, let gameID = UUID(uuidString: gameIDString) {
            router?.showGame(gameID)
        } else {
            router?.showNotificationCenter()
        }
    }
}
