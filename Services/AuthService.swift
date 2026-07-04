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

    /// True from the moment a password-reset code is verified until the new
    /// password is saved (or the attempt fails). `verifyOTP` establishes a real
    /// session — which would otherwise make RootView treat the user as fully
    /// signed in and route away mid-reset — so RootView checks this flag to
    /// stay on the auth flow until the password is actually updated.
    @Published private(set) var isRecoveringPassword = false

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
            throw AppAuthError.missingIDToken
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

    // MARK: - Email-first entry

    /// Whether an account already exists for this email, via the `email_exists`
    /// RPC (SECURITY DEFINER over `auth.users`, granted to `anon`) — lets the
    /// signed-out entry screen branch to sign-in vs sign-up without exposing
    /// `auth.users` directly.
    func emailExists(_ email: String) async throws -> Bool {
        try await supabase
            .rpc("email_exists", params: ["p_email": email])
            .execute()
            .value
    }

    // MARK: - Email / password

    /// The result of `signUp`: Supabase either returns a session right away,
    /// or — when the project requires email confirmation — just creates the
    /// user and returns no session, which callers must show, not ignore.
    enum SignUpOutcome {
        case signedIn
        case confirmationRequired
    }

    /// Creates a new account with email + password. The DB trigger creates the
    /// profile row on first sign-in, same as the Google flow, so we never insert
    /// into `profiles` here.
    func signUp(email: String, password: String) async throws -> SignUpOutcome {
        let response = try await supabase.auth.signUp(email: email, password: password)
        switch response {
        case .session:
            return .signedIn
        case .user:
            return .confirmationRequired
        }
        // `session` updates via the authStateChanges listener when a session comes back.
    }

    /// Signs in an existing user with email + password.
    func signIn(email: String, password: String) async throws {
        try await supabase.auth.signIn(email: email, password: password)
        // `session` updates via the authStateChanges listener.
    }

    // MARK: - Password reset (OTP code, not deep link)

    /// Emails a 6-digit recovery code to the given address.
    func requestPasswordReset(email: String) async throws {
        try await supabase.auth.resetPasswordForEmail(email)
    }

    /// Exchanges the emailed code for a session. This does sign the user in
    /// (that's how Supabase authorizes the follow-up password change), which is
    /// why `isRecoveringPassword` flips on here — cleared once `updatePassword`
    /// finishes or this attempt fails.
    func verifyPasswordResetCode(email: String, code: String) async throws {
        isRecoveringPassword = true
        do {
            let response = try await supabase.auth.verifyOTP(email: email, token: code, type: .recovery)
            guard case .session = response else {
                throw AppAuthError.missingSession
            }
        } catch {
            isRecoveringPassword = false
            throw error
        }
    }

    /// Sets a new password for the user authorized by `verifyPasswordResetCode`.
    func updatePassword(_ newPassword: String) async throws {
        defer { isRecoveringPassword = false }
        try await supabase.auth.update(user: UserAttributes(password: newPassword))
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
            throw AppAuthError.noPresenter
        }

        var top = root
        while let presented = top.presentedViewController {
            top = presented
        }
        return top
    }
}

enum AppAuthError: LocalizedError {
    case noPresenter
    case missingIDToken
    case missingSession

    var errorDescription: String? {
        switch self {
        case .noPresenter:    return "Couldn't find a window to present sign in."
        case .missingIDToken: return "Google didn't return an ID token."
        case .missingSession: return "That code didn't check out. Request a new one and try again."
        }
    }
}
