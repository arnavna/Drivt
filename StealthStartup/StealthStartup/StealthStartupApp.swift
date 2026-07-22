import Combine
import Supabase
import Auth

//
//  StealthStartupApp.swift
//  StealthStartup
//
//  Created by Suian Poudel on 6/28/26.
//

import SwiftUI
import GoogleSignIn
import UserNotifications

@main
struct StealthStartupApp: App {
    @UIApplicationDelegateAdaptor(PushNotificationAppDelegate.self) private var pushDelegate
    @StateObject private var auth = AuthService()
    @StateObject private var deepLinks = DeepLinkRouter()

    // Lifted up from RootTabView (which used to own this as a local
    // @StateObject) so PushNotificationAppDelegate — a plain class outside
    // the SwiftUI view tree — can be handed a reference and route a tapped
    // push notification's payload into it. Still injected all the way down
    // to RootTabView's tab content via .environmentObject below, same as before.
    @StateObject private var router = AppRouter()

    init() {
        ImagePipelineConfig.configure()
    }

    var body: some Scene {
        WindowGroup {
            RootView(auth: auth)
                .environmentObject(deepLinks)
                .environmentObject(router)
                .preferredColorScheme(.dark)
                .task {
                    pushDelegate.router = router

                    // One-time cleanup: pre-rebrand builds scheduled a repeating
                    // local notification under this identifier via the
                    // now-deleted `ReminderService`. `UNCalendarNotificationTrigger(repeats: true)`
                    // requests live in the OS notification center independent of
                    // app code/updates, so deleting the scheduling code alone
                    // never stopped it from firing on devices that already had
                    // it queued — this cancels it for any device still carrying
                    // it over from before the removal.
                    UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["dailyCarSpotReminder"])

                    try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])

                    // If the user granted permission, register with APNs so a
                    // device token reaches `PushNotificationAppDelegate` and
                    // gets uploaded via `PushTokenService`. No-ops harmlessly
                    // on the Simulator (no APNs support) or if permission was
                    // denied.
                    let settings = await UNUserNotificationCenter.current().notificationSettings()
                    if settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional {
                        UIApplication.shared.registerForRemoteNotifications()
                    }

                    // Deferred deep link: the web fallback page (app not
                    // installed) wrote "profile:<id>"/"invite:<id>" to the
                    // clipboard before sending the user to the App Store.
                    // First launch after install, feed it through the exact
                    // same capture + routing path a live Universal Link uses.
                    if let link = ReferralService.consumeClipboardHandoff() {
                        ReferralService.capture(link)
                        deepLinks.handle(link, isLoggedIn: auth.session != nil)
                    }
                }
                .onOpenURL { url in
                    // Google Sign In finishes in a Safari/ASWebAuthenticationSession
                    // and redirects back into the app via the reversed-client-ID URL
                    // scheme. Hand that callback URL to GoogleSignIn to complete auth.
                    GIDSignIn.sharedInstance.handle(url)

                    // Universal Link handling for /profile/* and /invite/*:
                    // persist the referrer id (if any) for later attribution,
                    // then let DeepLinkRouter decide sheet vs. sign-up push
                    // based on auth state, which isn't known at this call site.
                    if let link = ReferralService.parseIncomingURL(url) {
                        ReferralService.capture(link)
                        deepLinks.handle(link, isLoggedIn: auth.session != nil)
                    }

                    // Password-reset link tapped from the emailed "Reset Password"
                    // template. No-ops for any URL that isn't a recovery link.
                    Task { await auth.handlePasswordRecoveryLink(url) }
                }
        }
    }
}
