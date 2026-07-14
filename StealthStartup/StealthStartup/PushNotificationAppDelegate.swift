import UIKit

/// Bridges the two APNs callbacks that only exist on `UIApplicationDelegate`
/// (SwiftUI's `App` protocol has no equivalent) into `PushTokenService`.
/// Wired in via `@UIApplicationDelegateAdaptor` in `StealthStartupApp`.
///
/// Registration itself (`UIApplication.shared.registerForRemoteNotifications()`)
/// is triggered from `StealthStartupApp`'s launch `.task`, alongside the
/// existing local-reminder authorization request — both share the same
/// `UNUserNotificationCenter` permission prompt, so there's no separate
/// APNs-specific alert shown to the user.
final class PushNotificationAppDelegate: NSObject, UIApplicationDelegate {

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
}
