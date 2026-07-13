import Foundation
import UIKit

/// Builds outgoing referral/profile links and captures the referrer id from
/// an incoming invite link. No rewards/attribution logic runs off this yet —
/// the referrer id is just persisted so that can be built later.
enum ReferralService {

    /// Universal Links host — Vercel deployment serving the
    /// apple-app-site-association file for `/profile/*` and `/invite/*`.
    private static let httpsHost = "stealth-startup-apex-car.vercel.app"

    private static let pendingReferrerKey = "pendingReferrerID"
    private static let pendingProfileTargetKey = "pendingProfileTargetID"
    private static let clipboardHandoffCheckedKey = "didCheckClipboardHandoff"

    // MARK: - Outgoing

    /// The https link to share, e.g. `https://<host>/invite/<userID>`. This
    /// is what's actually shared — a bare `apex://` link isn't rendered as
    /// tappable by Messages/Mail. With Associated Domains + AASA set up for
    /// this host, the same link opens the app directly as a universal link
    /// when installed; `apex://invite` is still the scheme
    /// `parseIncomingURL` recognizes below for same-scheme opens.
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
    /// at signup, from an already-parsed link — call sites are
    /// `StealthStartupApp.onOpenURL` (via `parseIncomingURL`) and
    /// `consumeClipboardHandoff` (deferred deep link). First-touch: an
    /// already-stored referrer isn't overwritten by a later link.
    static func capture(_ link: IncomingLink) {
        guard case .invite(let referrerID) = link, pendingReferrerID == nil else { return }
        UserDefaults.standard.set(referrerID.uuidString, forKey: pendingReferrerKey)
    }

    /// The persisted referrer id, if an invite link was captured and not yet consumed.
    static var pendingReferrerID: UUID? {
        UserDefaults.standard.string(forKey: pendingReferrerKey).flatMap(UUID.init)
    }

    /// The persisted profile-preview target, set when a logged-out user
    /// opens a `/profile/*` link — `DeepLinkRouter.handle` writes this, and
    /// `RootView` reads + clears it once a session exists (sign-up OR
    /// sign-in — either is fine, viewing a profile needs no attribution).
    static var pendingProfileTargetID: UUID? {
        UserDefaults.standard.string(forKey: pendingProfileTargetKey).flatMap(UUID.init)
    }

    static func setPendingProfileTarget(_ userID: UUID) {
        UserDefaults.standard.set(userID.uuidString, forKey: pendingProfileTargetKey)
    }

    static func clearPendingProfileTarget() {
        UserDefaults.standard.removeObject(forKey: pendingProfileTargetKey)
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

    // MARK: - Deferred deep linking (clipboard handoff)

    /// One-time (first-launch-only, tracked by `clipboardHandoffCheckedKey`)
    /// check for a `"profile:<id>"` / `"invite:<id>"` token the web fallback
    /// page wrote before redirecting to the App Store when the app wasn't
    /// installed. Checking only once — instead of on every launch — avoids
    /// repeatedly triggering iOS's "Allow Paste" system prompt for clipboard
    /// content this app didn't write. Clears the clipboard either way so a
    /// stray token can't be read twice or leak into some other app's paste.
    static func consumeClipboardHandoff() -> IncomingLink? {
        guard !UserDefaults.standard.bool(forKey: clipboardHandoffCheckedKey) else { return nil }
        UserDefaults.standard.set(true, forKey: clipboardHandoffCheckedKey)

        guard let text = UIPasteboard.general.string else { return nil }
        UIPasteboard.general.string = ""

        let parts = text.split(separator: ":", maxSplits: 1)
        guard parts.count == 2, let id = UUID(uuidString: String(parts[1])) else { return nil }

        switch parts[0] {
        case "profile": return .profile(userID: id)
        case "invite": return .invite(referrerID: id)
        default: return nil
        }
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
