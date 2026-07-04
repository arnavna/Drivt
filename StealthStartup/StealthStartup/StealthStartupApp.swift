import Combine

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
    var body: some Scene {
        WindowGroup {
            RootView()
                .preferredColorScheme(.dark)
                .onOpenURL { url in
                    // Google Sign In finishes in a Safari/ASWebAuthenticationSession
                    // and redirects back into the app via the reversed-client-ID URL
                    // scheme. Hand that callback URL to GoogleSignIn to complete auth.
                    GIDSignIn.sharedInstance.handle(url)
                }
        }
    }
}
