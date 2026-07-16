import Foundation

/// Pushable destinations within the auth flow's single NavigationStack
/// (rooted in WelcomeView). OnboardingView is deliberately excluded — it's a
/// root-level state swap in RootView, not a pushed screen, since a user
/// shouldn't be able to back out of it.
enum AuthRoute: Hashable {
    case signUp
    case signIn
    case verifyEmail(String)
    case forgotPassword(String)
    case createPassword(email: String)
}
