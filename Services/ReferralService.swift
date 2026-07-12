import Foundation

/// Builds outgoing referral/profile links and captures the referrer id from
/// an incoming invite link. No rewards/attribution logic runs off this yet —
/// the referrer id is just persisted so that can be built later.
enum ReferralService {

    /// Universal Links host — Vercel free-tier deployment serving the
    /// apple-app-site-association file for `/profile/*` and `/invite/*`.
    /// TODO: replace with the actual assigned `<project>.vercel.app` domain
    /// once deployed, and re-add `applinks:<that domain>` in Associated
    /// Domains (Xcode) to match.
    private static let httpsHost = "REPLACE_WITH_VERCEL_DOMAIN.vercel.app"

    private static let pendingReferrerKey = "pendingReferrerID"

    // MARK: - Outgoing

    /// The https link to share, e.g. `https://<host>/invite/<userID>`. This
    /// is what's actually shared — a bare `apex://` link isn't rendered as
    /// tappable by Messages/Mail. With Associated Domains + AASA set up for
    /// this host, the same link opens the app directly as a universal link
    /// when installed; `apex://invite` is still the scheme
    /// `captureIncomingURL` recognizes below for same-scheme opens.
    static func inviteLinkHTTPS(referrerID: UUID) -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = httpsHost
        components.path = "/invite/\(referrerID.uuidString)"
        return components.url!
    }

    /// The https link to share a profile, e.g. `https://<host>/profile/<userID>`.
    static func profileLinkHTTPS(userID: UUID) -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = httpsHost
        components.path = "/profile/\(userID.uuidString)"
        return components.url!
    }

    // MARK: - Incoming

    enum IncomingLink {
        case invite(referrerID: UUID)
        case profile(userID: UUID)
    }

    /// Parses `apex://invite/<id>`, `apex://profile/<id>`,
    /// `https://<host>/invite/<id>`, or `https://<host>/profile/<id>` into
    /// the id it carries. Returns `nil` for anything else.
    static func parseIncomingURL(_ url: URL) -> IncomingLink? {
        guard
            let components = URLComponents(url: url, resolvingAgainstBaseURL: true),
            let (kind, remainder) = kindAndPathComponents(components),
            let idString = remainder.first,
            let id = UUID(uuidString: idString)
        else { return nil }

        switch kind {
        case .invite: return .invite(referrerID: id)
        case .profile: return .profile(userID: id)
        }
    }

    /// Captures an incoming invite link's referrer id for later attribution
    /// at signup. First-touch: an already-stored referrer isn't overwritten
    /// by a later link.
    static func captureIncomingURL(_ url: URL) {
        guard case .invite(let referrerID) = parseIncomingURL(url), pendingReferrerID == nil else { return }
        UserDefaults.standard.set(referrerID.uuidString, forKey: pendingReferrerKey)
    }

    /// The persisted referrer id, if an invite link was captured and not yet consumed.
    static var pendingReferrerID: UUID? {
        UserDefaults.standard.string(forKey: pendingReferrerKey).flatMap(UUID.init)
    }

    /// Writes the pending referrer id (if any) to `profiles.referrer_id` and
    /// clears it. Call once, right after a session is first established for
    /// a brand-new signup — immediately for a no-confirmation signup, or
    /// after OTP verification when email confirmation is required, since
    /// the trigger-created `profiles` row (and its owner-only UPDATE policy)
    /// only exists once a real session is live. No-ops if no invite/profile
    /// link was opened before signing up. Best-effort: a failed write leaves
    /// `pendingReferrerID` in place rather than silently losing it.
    static func consumePendingReferrer(userService: UserService = UserService()) async {
        guard let referrerID = pendingReferrerID else { return }
        do {
            try await userService.setReferrer(referrerID)
            clearPendingReferrer()
        } catch {
            // Left in place for a retry at the next consume call site.
        }
    }

    /// Clears the persisted referrer id once it's been written to `profiles`.
    static func clearPendingReferrer() {
        UserDefaults.standard.removeObject(forKey: pendingReferrerKey)
    }

    private enum LinkKind { case invite, profile }

    /// Splits a URL into its link kind and the path components after it —
    /// `apex://invite/<id>` has `invite` as the host and `<id>` as the sole
    /// path component, while `https://<host>/invite/<id>` has `invite` as
    /// the first path component and `<id>` as the second. Normalizing both
    /// to (kind, [remaining components]) lets `parseIncomingURL` read the id
    /// the same way regardless of scheme.
    private static func kindAndPathComponents(_ components: URLComponents) -> (LinkKind, [String])? {
        let kindString: String?
        let remainder: [String]
        switch components.scheme {
        case "apex":
            kindString = components.host
            remainder = components.path.split(separator: "/").map(String.init)
        case "https":
            guard components.host == httpsHost else { return nil }
            let parts = components.path.split(separator: "/").map(String.init)
            kindString = parts.first
            remainder = Array(parts.dropFirst())
        default:
            return nil
        }

        switch kindString {
        case "invite": return (.invite, remainder)
        case "profile": return (.profile, remainder)
        default: return nil
        }
    }
}
