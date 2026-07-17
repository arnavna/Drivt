import Foundation
import Combine
import Supabase
import GoogleSignIn
import AuthenticationServices
import CryptoKit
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

    /// True from the moment a password-reset link is exchanged for a session
    /// until the new password is saved (or the attempt fails). That exchange
    /// establishes a real session — which would otherwise make RootView treat
    /// the user as fully signed in and route away mid-reset — so RootView
    /// checks this flag to stay on the reset screen until the password is
    /// actually updated.
    @Published private(set) var isRecoveringPassword = false

    /// True once the `authStateChanges` listener has delivered its first
    /// event — i.e. Supabase has finished checking the keychain for a
    /// restored session, however that check turned out. `session == nil`
    /// before this flips is "haven't checked yet," not "signed out"; RootView
    /// uses this distinction to show a startup splash instead of flashing
    /// `WelcomeView` for a still-logged-in user during that gap.
    @Published private(set) var hasResolvedSession = false

    /// Set by `requestPasswordReset` to 60 seconds out; `ForgotPasswordView`
    /// derives its resend cooldown from this rather than its own local timer
    /// state, since living here (on the `EnvironmentObject` shared across the
    /// view's presentations) means dismissing and reopening the forgot-password
    /// sheet can't reset — and bypass — the cooldown.
    @Published private(set) var passwordResetCooldownUntil: Date?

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
                    self?.hasResolvedSession = true
                    continue
                }
                self?.session = session
                self?.hasResolvedSession = true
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

    // MARK: - Apple Sign In

    /// Runs native Sign in with Apple, then exchanges the Apple identity token
    /// for a Supabase session via `signInWithIdToken`. Mirrors `signInWithGoogle`
    /// above: same DB trigger creates the `profiles` row on first sign-in, so
    /// onboarding (`RootView`'s `profile.username == nil` check) picks up an
    /// Apple-created account exactly like a Google or email one — no
    /// provider-specific branch needed there.
    ///
    /// Apple requires a nonce round-trip to prevent replay: a random raw nonce
    /// is SHA256-hashed and attached to the request Apple signs over, and the
    /// same raw nonce is handed to Supabase, which hashes it again to verify
    /// against the nonce claim inside the returned identity token.
    func signInWithApple() async throws {
        let rawNonce = Self.randomNonceString()
        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedScopes = [.fullName, .email]
        request.nonce = Self.sha256(rawNonce)

        let presenter = try Self.rootViewController()
        let coordinator = AppleSignInCoordinator(presenter: presenter)
        let authorization = try await coordinator.perform(request: request)

        guard
            let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
            let identityTokenData = credential.identityToken,
            let idToken = String(data: identityTokenData, encoding: .utf8)
        else {
            throw AppAuthError.missingAppleIdentityToken
        }

        // Apple only includes the user's name in `credential.fullName` on the
        // very first authorization for this app — Supabase forwards whatever
        // it gets as `user_metadata.full_name`, which `UserService.oauthDisplayName()`
        // and OnboardingView already read for Google. A skipped/absent name here
        // falls through to that same email-derived placeholder, no extra
        // handling required.
        try await supabase.auth.signInWithIdToken(
            credentials: OpenIDConnectCredentials(
                provider: .apple,
                idToken: idToken,
                nonce: rawNonce
            )
        )
        // `session` updates via the authStateChanges listener.
    }

    private static func randomNonceString(length: Int = 32) -> String {
        var randomBytes = [UInt8](repeating: 0, count: length)
        let status = SecRandomCopyBytes(kSecRandomDefault, randomBytes.count, &randomBytes)
        precondition(status == errSecSuccess, "Unable to generate nonce, SecRandomCopyBytes failed with OSStatus \(status)")

        let charset: [Character] = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        return String(randomBytes.map { charset[Int($0) % charset.count] })
    }

    private static func sha256(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }

    // MARK: - Auth provider lookup

    /// The auth providers already linked to this email (e.g. `["google"]`,
    /// `["email"]`, or `[]` for no account), via the `get_auth_providers` RPC
    /// (SECURITY DEFINER over `auth.identities`/`auth.users`, granted to
    /// `anon`). Used by SignInView to tell a Google-only account apart from a
    /// genuinely wrong password after `signIn` fails with `.invalidCredentials`.
    func authProviders(for email: String) async throws -> [String] {
        try await supabase
            .rpc("get_auth_providers", params: ["p_email": email])
            .execute()
            .value
    }

    // MARK: - Email / password

    /// The result of `signUp`: Supabase either returns a session right away,
    /// creates the user and returns no session (email confirmation required),
    /// or — silently, with neither a session nor an error — returns an
    /// obfuscated user for an email that's already registered. See
    /// `.emailInUse` below for why that third case needs its own branch.
    enum SignUpOutcome {
        case signedIn
        case confirmationRequired
        case emailInUse
    }

    /// Creates a new account with email + password. The DB trigger creates the
    /// profile row on first sign-in, same as the Google flow, so we never insert
    /// into `profiles` here.
    func signUp(email: String, password: String) async throws -> SignUpOutcome {
        let response = try await supabase.auth.signUp(email: email, password: password)
        switch response {
        case .session:
            return .signedIn
        case .user(let user):
            // When "Confirm email" is on, Supabase won't say "this email is
            // taken" for a signUp on an already-registered address — that
            // would let callers enumerate accounts. Instead it returns a
            // fake user with no identities and never sends a confirmation
            // email, which otherwise looks identical to a real signup and
            // leaves the user stuck on the OTP screen with no code coming.
            // A genuinely new signup always has at least one (unconfirmed)
            // identity attached, so an empty/missing array means "no new
            // user was actually created."
            if user.identities?.isEmpty ?? true {
                return .emailInUse
            }
            return .confirmationRequired
        }
        // `session` updates via the authStateChanges listener when a session comes back.
    }

    /// Signs in an existing user with email + password.
    func signIn(email: String, password: String) async throws {
        try await supabase.auth.signIn(email: email, password: password)
        // `session` updates via the authStateChanges listener.
    }

    // MARK: - Email signup verification (OTP code)

    /// Verifies the 6-digit code from the "Confirm signup" email. This activates
    /// the account and establishes a session, so an unverified account can never
    /// reach Home. `session` updates via the authStateChanges listener, which is
    /// what routes RootView into onboarding/tabs. Throws on a wrong/expired code.
    func verifyEmailSignup(email: String, code: String) async throws {
        let response = try await supabase.auth.verifyOTP(email: email, token: code, type: .signup)
        guard case .session = response else {
            throw AppAuthError.missingSession
        }
    }

    /// Re-sends the signup confirmation code — for a code that expired or never
    /// arrived — without creating a second account.
    func resendSignupCode(email: String) async throws {
        try await supabase.auth.resend(email: email, type: .signup)
    }

    // MARK: - Password reset (deep link, not OTP code)

    /// Redirect embedded in the password-reset email's link. Reuses the same
    /// `apex://` custom scheme already registered for referral links (see
    /// Info.plist / ReferralService) — no separate URL scheme needed.
    private static let passwordRecoveryRedirectURL = URL(string: "apex://reset-password")!

    private static let passwordResetCooldownSeconds: TimeInterval = 60

    /// Emails a reset link to the given address. Supabase's "Reset Password"
    /// template is a clickable link (`{{ .ConfirmationURL }}`), unlike the
    /// signup/link-account flows elsewhere in this file — there's no numeric
    /// code to ask the user for. See `handlePasswordRecoveryLink` for the
    /// other half of this.
    func requestPasswordReset(email: String) async throws {
        try await supabase.auth.resetPasswordForEmail(email, redirectTo: Self.passwordRecoveryRedirectURL)
        passwordResetCooldownUntil = Date().addingTimeInterval(Self.passwordResetCooldownSeconds)
    }

    /// Called from the app's `.onOpenURL` for every incoming URL — ignores
    /// anything that isn't our own password-recovery redirect (Google's
    /// sign-in callback and referral links are handled elsewhere in that same
    /// handler). Matched by scheme+host against `passwordRecoveryRedirectURL`
    /// rather than by sniffing a `type=recovery` query param: Supabase's docs
    /// only confirm that param on the *server-side* verify link, not on what
    /// actually comes back on the `redirectTo` we control — relying on it
    /// silently no-op'd this method and left the app stuck on whatever screen
    /// was already showing. We chose `redirectTo`, so matching against it
    /// directly is the one signal guaranteed to be there.
    ///
    /// The `code` param on a match exchanges for a real session, which is
    /// exactly what authorizes the follow-up `updatePassword` call — so
    /// `isRecoveringPassword` flips on first, before the exchange, so RootView
    /// can present the reset screen immediately rather than waiting on the
    /// exchange to finish. Cleared by `updatePassword` on success, or left on
    /// (with an error surfaced there) if the link turns out to be
    /// invalid/expired — the reset screen stays up so the user isn't dumped
    /// back onto a blank Welcome screen mid-recovery.
    func handlePasswordRecoveryLink(_ url: URL) async {
        guard Self.isPasswordRecoveryRedirect(url) else { return }
        isRecoveringPassword = true
        try? await supabase.auth.session(from: url)
    }

    private static func isPasswordRecoveryRedirect(_ url: URL) -> Bool {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let expected = URLComponents(url: passwordRecoveryRedirectURL, resolvingAgainstBaseURL: false)
        else {
            return false
        }
        return components.scheme?.lowercased() == expected.scheme?.lowercased()
            && components.host?.lowercased() == expected.host?.lowercased()
    }

    /// Sets a new password for the user authorized by `handlePasswordRecoveryLink`.
    ///
    /// On success this also clears `isRecoveringPassword`. ResetPasswordView
    /// itself decides when to actually dismiss (after the user acknowledges a
    /// success alert) rather than this flag driving that directly — see
    /// RootView for why. The follow-up `GET /user` still runs to keep the
    /// identities list accurate for anything else that reads it.
    func updatePassword(_ newPassword: String) async throws {
        do {
            try await supabase.auth.update(user: UserAttributes(password: newPassword))
        } catch {
            isRecoveringPassword = false
            if Self.isSessionInvalidatedError(error) {
                // The account behind this session no longer exists server-side
                // (e.g. deleted mid-session). Clear the dead session locally
                // instead of leaving RootView routed back into this screen on
                // every future launch, and surface something the user can act
                // on rather than GoTrue's raw error text.
                try? await signOut()
                throw AppAuthError.sessionExpired
            }
            throw error
        }

        // The password write above is the operation that decides success. The
        // follow-up refresh is best-effort — a failed `GET /user` must NOT
        // surface as a failed password change, or the user is stranded on the
        // screen and the retry hits "new password must be different" against the
        // account that already updated. Clear the flag regardless so RootView
        // routes to Home; only a genuinely failed write (above) keeps it here.
        try? await refreshSessionUser()
        isRecoveringPassword = false
    }

    /// Lets `ResetPasswordView` back out of the recovery flow manually (chevron
    /// tap) without completing `updatePassword`. Signs out rather than just
    /// clearing the flag: the recovery link's session is still fully live at
    /// this point, and leaving it active would let a manual exit double as a
    /// backdoor sign-in with the *old* (allegedly forgotten) password left
    /// unchanged. `signOut` already clears `isRecoveringPassword` itself, so
    /// `RootView` both drops back to `WelcomeView` and is ready to present this
    /// screen again if the user taps another recovery link this session.
    func cancelPasswordRecovery() async {
        try? await signOut()
    }

    /// Checked from `ResetPasswordView.onAppear`: does the recovery session
    /// still resolve server-side? Reuses the same `GET /user` +
    /// `isSessionInvalidatedError` check `updatePassword` relies on, so a stale
    /// or already-expired link is caught before the user fills out the form
    /// rather than only on submit.
    ///
    /// `handlePasswordRecoveryLink` flips `isRecoveringPassword` on *before*
    /// awaiting `session(from:)` (see that method), and `RootView` presents
    /// this screen off that flag — so it's possible for `ResetPasswordView` to
    /// appear and run this check before the code-for-session exchange has
    /// actually finished populating `session`. A bare `session == nil` read
    /// here would misreport that in-flight exchange as an expired link, so
    /// this retries briefly (up to 3 times, 0.5s apart) to give the exchange
    /// a moment to land before concluding the session is genuinely absent.
    func verifyRecoverySessionValid() async -> Bool {
        for attempt in 0..<3 {
            if session != nil { break }
            if attempt == 2 { return false }
            try? await Task.sleep(for: .seconds(0.5))
        }
        guard session != nil else { return false }
        do {
            _ = try await supabase.auth.user()
            return true
        } catch {
            if Self.isSessionInvalidatedError(error) {
                isRecoveringPassword = false
                try? await signOut()
            }
            return false
        }
    }

    /// True for errors indicating the session's underlying user/session no
    /// longer exists server-side (deleted account, expired/reused refresh
    /// token, etc.) — as opposed to a transient network failure. Used to
    /// decide when a stale local session should be force-cleared rather than
    /// just surfaced as a normal error.
    static func isSessionInvalidatedError(_ error: Error) -> Bool {
        if let authError = error as? AuthError {
            switch authError {
            case .sessionMissing:
                return true
            case .api(_, let errorCode, _, _):
                switch errorCode {
                case .userNotFound, .sessionNotFound, .sessionExpired,
                     .refreshTokenNotFound, .refreshTokenAlreadyUsed,
                     .badJWT, .invalidJWT:
                    return true
                default:
                    return false
                }
            default:
                return false
            }
        }
        // `.single()` on a deleted user's `profiles` row (cascaded away with
        // the `auth.users` row) surfaces as PostgREST "no rows returned".
        if let postgrestError = error as? PostgrestError {
            return postgrestError.code == "PGRST116"
        }
        return false
    }

    /// Re-fetches the current user via `GET /user` and folds it into `session`,
    /// so anything derived from `session.user` (like identities) reflects
    /// server-side changes that a prior mutation's response might not have.
    private func refreshSessionUser() async throws {
        guard var refreshedSession = session else { return }
        refreshedSession.user = try await supabase.auth.user()
        session = refreshedSession
    }

    // MARK: - Sign out

    func signOut() async throws {
        let signedOutUserID = session?.user.id
        try await supabase.auth.signOut()
        GIDSignIn.sharedInstance.signOut()
        isRecoveringPassword = false
        // Disk-cached text data (Home feed, etc.) is keyed by user id — wipe
        // it so a different account signing in on this device never reads
        // back another user's cached content. Best-effort: a miss here just
        // means a stale file lingers in Caches/, which the OS can evict.
        if let signedOutUserID {
            HomeFeedSnapshot.clear(userID: signedOutUserID)
            GarageFeedSnapshot.clear(userID: signedOutUserID)
            GarageSpotsSnapshot.clear(userID: signedOutUserID)
            GroupsFeedSnapshot.clear(userID: signedOutUserID)
            MapPinsSnapshot.clear(userID: signedOutUserID)
            MapDrawerSnapshot.clear(userID: signedOutUserID)
            FeaturedGameSnapshot.clear(userID: signedOutUserID)
            NotificationsSnapshot.clear(userID: signedOutUserID)
            SocialRelationsSnapshot.clear(userID: signedOutUserID)
        }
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
    case missingAppleIdentityToken
    case missingSession
    case sessionExpired

    var errorDescription: String? {
        switch self {
        case .noPresenter:    return "Couldn't find a window to present sign in."
        case .missingIDToken: return "Google didn't return an ID token."
        case .missingAppleIdentityToken: return "Apple didn't return an identity token."
        case .missingSession: return "That code didn't check out. Request a new one and try again."
        case .sessionExpired: return "Your session has expired. Please sign in again."
        }
    }
}

/// Bridges Sign in with Apple's delegate-based `ASAuthorizationController` API
/// to `async/await`. Retained for the duration of `perform(request:)` by being
/// held in the caller's local scope across the `await` — ARC keeps it alive
/// until the continuation resumes.
private final class AppleSignInCoordinator: NSObject, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    private let presenter: UIViewController
    private var continuation: CheckedContinuation<ASAuthorization, Error>?

    init(presenter: UIViewController) {
        self.presenter = presenter
    }

    func perform(request: ASAuthorizationAppleIDRequest) async throws -> ASAuthorization {
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            let controller = ASAuthorizationController(authorizationRequests: [request])
            controller.delegate = self
            controller.presentationContextProvider = self
            controller.performRequests()
        }
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        continuation?.resume(returning: authorization)
        continuation = nil
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        continuation?.resume(throwing: error)
        continuation = nil
    }

    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        presenter.view.window ?? ASPresentationAnchor()
    }
}
