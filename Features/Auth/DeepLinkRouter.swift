import Combine
import Foundation

/// Coordinates where an incoming Universal Link (`/profile/*`, `/invite/*`)
/// should land, since that depends on auth state known only at `RootView`/
/// `WelcomeView` — not at the `.onOpenURL` call site in `StealthStartupApp`.
/// Referrer persistence for signup attribution is handled separately by
/// `ReferralService.capture`; this only drives navigation, except for
/// `pendingProfileTargetID` below, which has to be persisted (not just
/// in-memory) so it survives the app relaunch a deferred deep link implies.
@MainActor
final class DeepLinkRouter: ObservableObject {
    /// Set when a logged-in user opens a `/profile/*` or `/invite/*` link —
    /// `RootView` presents `ProfilePreviewView` as a sheet keyed on this.
    @Published var profileIDToShow: UUID?

    /// Set when a logged-out user opens either link kind — `WelcomeView`
    /// pushes `.signUp` and clears this once consumed.
    @Published var shouldRouteToSignUp = false

    func handle(_ link: ReferralService.IncomingLink, isLoggedIn: Bool) {
        if isLoggedIn {
            switch link {
            case .invite(let referrerID): profileIDToShow = referrerID
            case .profile(let userID): profileIDToShow = userID
            }
            return
        }

        // Logged out: only a /profile/* link needs a target to come back
        // to post-auth — an invite's referrer id is already persisted by
        // ReferralService.capture, and doesn't drive navigation on its own.
        if case .profile(let userID) = link {
            ReferralService.setPendingProfileTarget(userID)
        }
        shouldRouteToSignUp = true
    }
}
