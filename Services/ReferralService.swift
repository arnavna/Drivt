import Foundation

/// Builds outgoing referral links and captures the `ref` param from an
/// incoming invite link. No rewards/attribution logic runs off this yet —
/// the referrer id is just persisted so that can be built later.
enum ReferralService {

    /// Placeholder web fallback host until a real domain is registered and
    /// wired up with an Associated Domains entitlement + apple-app-site-association.
    /// Until then this https link opens Safari, not the app.
    private static let httpsHost = "apex.app"

    private static let pendingReferrerKey = "pendingReferrerID"

    // MARK: - Outgoing

    /// The https link to share, e.g. `https://apex.app/invite?ref=<userID>`.
    /// This is what's actually shared — a bare `apex://` link isn't rendered
    /// as tappable by Messages/Mail. Once Associated Domains + an
    /// apple-app-site-association file are set up for this host, the same
    /// link opens the app directly as a universal link; `apex://invite` is
    /// still the scheme `captureIncomingURL` recognizes below.
    static func inviteLinkHTTPSFallback(referrerID: UUID) -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = httpsHost
        components.path = "/invite"
        components.queryItems = [URLQueryItem(name: "ref", value: referrerID.uuidString)]
        return components.url!
    }

    // MARK: - Incoming

    /// Parses a `ref` query param off either `apex://invite?ref=` or
    /// `https://apex.app/invite?ref=` and persists it for later attribution.
    /// First-touch: an already-stored referrer isn't overwritten by a later link.
    static func captureIncomingURL(_ url: URL) {
        guard
            let components = URLComponents(url: url, resolvingAgainstBaseURL: true),
            isInviteLink(components),
            let ref = components.queryItems?.first(where: { $0.name == "ref" })?.value,
            UUID(uuidString: ref) != nil,
            pendingReferrerID == nil
        else { return }

        UserDefaults.standard.set(ref, forKey: pendingReferrerKey)
    }

    /// The persisted referrer id, if an invite link was captured and not yet consumed.
    static var pendingReferrerID: UUID? {
        UserDefaults.standard.string(forKey: pendingReferrerKey).flatMap(UUID.init)
    }

    private static func isInviteLink(_ components: URLComponents) -> Bool {
        switch components.scheme {
        case "apex":
            return components.host == "invite"
        case "https":
            return components.host == httpsHost && components.path == "/invite"
        default:
            return false
        }
    }
}
