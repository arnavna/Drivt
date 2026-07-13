import Combine
import Foundation

/// Coordinates where an incoming Universal Link (`/profile/*`, `/invite/*`)
/// should land, since that depends on auth state known only at `RootView`/
/// `WelcomeView` — not at the `.onOpenURL` call site in `StealthStartupApp`.
/// Referrer persistence for signup attribution is handled separately by
/// `ReferralService.captureIncomingURL`; this only drives navigation.
@MainActor
final class DeepLinkRouter: ObservableObject {
    /// Set when a logged-in user opens a `/profile/*` or `/invite/*` link —
    /// `RootView` presents `ProfilePreviewView` as a sheet keyed on this.
    @Published var profileIDToShow: UUID?

    /// Set when a logged-out user opens either link kind — `WelcomeView`
    /// pushes `.signUp` and clears this once consumed.
    @Published var shouldRouteToSignUp = false

    func handle(_ link: ReferralService.IncomingLink, isLoggedIn: Bool) {
        let id: UUID
        switch link {
        case .invite(let referrerID): id = referrerID
        case .profile(let userID): id = userID
        }

        if isLoggedIn {
            profileIDToShow = id
        } else {
            shouldRouteToSignUp = true
        }
    }
}
