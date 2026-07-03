import Foundation
import Combine
import Supabase
import GoogleSignIn
import UIKit

/// Owns the app's authentication state and the native Google Sign In flow.
///
/// Observe `session` from SwiftUI to branch between signed-in and signed-out UI.
/// Data access still goes through the other services — this one only handles auth.
@MainActor
final class AuthService: ObservableObject {

    /// The current Supabase session, or `nil` when signed out.
    /// Kept in sync with Supabase via the `authStateChanges` listener below.
    @Published private(set) var session: Session?

    /// The signed-in user's id, convenient for building storage paths / queries.
    var currentUserID: UUID? { session?.user.id }

    private var listenerTask: Task<Void, Never>?

    init() {
        // Reflect any session Supabase restored from the keychain on launch,
        // then keep `session` updated for every future auth change.
        listenerTask = Task { [weak self] in
            for await (event, session) in supabase.auth.authStateChanges {
                guard case .initialSession = event else {
                    self?.session = session
                    continue
                }
                self?.session = session
            }
        }
    }

    deinit {
        listenerTask?.cancel()
    }

    // MARK: - Google Sign In

    /// Runs native Google Sign In, then exchanges the Google ID token for a
    /// Supabase session via `signInWithIdToken`.
    func signInWithGoogle() async throws {
        let presenter = try Self.rootViewController()

        // Present Google's native sign-in sheet.
        let result = try await GIDSignIn.sharedInstance.signIn(withPresenting: presenter)

        guard let idToken = result.user.idToken?.tokenString else {
            throw AuthError.missingIDToken
        }
        let accessToken = result.user.accessToken.tokenString

        // Hand Google's tokens to Supabase. The DB trigger creates the profile
        // row on first sign-in, so we never insert into `profiles` here.
        try await supabase.auth.signInWithIdToken(
            credentials: OpenIDConnectCredentials(
                provider: .google,
                idToken: idToken,
                accessToken: accessToken
            )
        )
        // `session` updates via the authStateChanges listener.
    }

    // MARK: - Sign out

    func signOut() async throws {
        try await supabase.auth.signOut()
        GIDSignIn.sharedInstance.signOut()
    }

    // MARK: - Helpers

    /// Finds the topmost view controller to present Google Sign In from.
    private static func rootViewController() throws -> UIViewController {
        guard
            let scene = UIApplication.shared.connectedScenes
                .first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene,
            let root = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController
        else {
            throw AuthError.noPresenter
        }

        var top = root
        while let presented = top.presentedViewController {
            top = presented
        }
        return top
    }
}

enum AuthError: LocalizedError {
    case noPresenter
    case missingIDToken

    var errorDescription: String? {
        switch self {
        case .noPresenter:    return "Couldn't find a window to present sign in."
        case .missingIDToken: return "Google didn't return an ID token."
        }
    }
}
