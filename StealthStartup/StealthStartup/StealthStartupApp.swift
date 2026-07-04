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

@main
struct StealthStartupApp: App {
    @StateObject private var auth = AuthService()

    var body: some Scene {
        WindowGroup {
            RootView(auth: auth)
                .preferredColorScheme(.dark)
                .task {
                    await ReminderService.requestAuthorizationIfNeeded()
                }
                .onOpenURL { url in
                    // Google Sign In finishes in a Safari/ASWebAuthenticationSession
                    // and redirects back into the app via the reversed-client-ID URL
                    // scheme. Hand that callback URL to GoogleSignIn to complete auth.
                    GIDSignIn.sharedInstance.handle(url)

                    // Referral invite links (apex://invite?ref= or the https
                    // fallback) — persists the referrer for later attribution.
                    ReferralService.captureIncomingURL(url)

                    // Password-reset link tapped from the emailed "Reset Password"
                    // template. No-ops for any URL that isn't a recovery link.
                    Task { await auth.handlePasswordRecoveryLink(url) }
                }
        }
    }
}
