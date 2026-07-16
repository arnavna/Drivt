import Foundation
import Supabase
import UIKit
import Combine

/// A row in `profiles`. Column names match the schema exactly (snake_case),
/// mapped to Swift camelCase via CodingKeys.
struct Profile: Codable, Identifiable, Sendable {
    let id: UUID
    var username: String?
    var displayName: String?
    var avatarURL: String?
    var dailyDriverCarID: UUID?
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case username
        case displayName      = "display_name"
        case avatarURL        = "avatar_url"
        case dailyDriverCarID = "daily_driver_car_id"
        case createdAt        = "created_at"
    }
}

/// The 3 notification-category toggles Settings exposes — a row in
/// `user_settings` (see that migration), decoded as just these columns.
struct NotificationPreferences: Codable, Sendable {
    var gameNotificationsEnabled: Bool
    var friendNotificationsEnabled: Bool
    var spotEngagementNotificationsEnabled: Bool

    enum CodingKeys: String, CodingKey {
        case gameNotificationsEnabled           = "game_notifications_enabled"
        case friendNotificationsEnabled         = "friend_notifications_enabled"
        case spotEngagementNotificationsEnabled = "spot_engagement_notifications_enabled"
    }

    /// Matches `user_settings`' column defaults — what a user with no row
    /// yet effectively has.
    static let defaults = NotificationPreferences(
        gameNotificationsEnabled: true,
        friendNotificationsEnabled: true,
        spotEngagementNotificationsEnabled: true
    )
}

/// Reads and writes the signed-in user's own profile, including avatar upload.
final class UserService {

    private let bucket = "avatars"

    /// The current user's id, or throws if signed out.
    private func requireUserID() async throws -> UUID {
        try await supabase.auth.session.user.id
    }

    // MARK: - Read

    /// Fetches the signed-in user's profile row.
    func fetchProfile() async throws -> Profile {
        let userID = try await requireUserID()
        return try await supabase
            .from("profiles")
            .select()
            .eq("id", value: userID)
            .single()
            .execute()
            .value
    }

    /// Fetches an arbitrary user's profile row by id — for viewing someone
    /// else's profile (e.g. the profile preview sheet), as opposed to
    /// `fetchProfile()` which is always the signed-in user.
    func fetchProfile(id: UUID) async throws -> Profile {
        try await supabase
            .from("profiles")
            .select()
            .eq("id", value: id)
            .single()
            .execute()
            .value
    }

    // MARK: - Update

    /// Updates the display name and/or username on the current user's profile.
    /// Pass `nil` for a field to leave it unchanged. Returns the updated row.
    @discardableResult
    func updateProfile(displayName: String? = nil, username: String? = nil) async throws -> Profile {
        let userID = try await requireUserID()

        // Only send the fields the caller actually provided.
        var changes: [String: String] = [:]
        if let displayName { changes["display_name"] = displayName }
        if let username { changes["username"] = username }

        do {
            return try await supabase
                .from("profiles")
                .update(changes)
                .eq("id", value: userID)
                .single()
                .execute()
                .value
        } catch let error as PostgrestError where error.code == "23505" {
            throw UserServiceError.usernameTaken
        }
    }

    // MARK: - Location sharing
    //
    // Gates whether the user's spots appear as pins on friends' Crew maps
    // (ActivityService.fetchMapActivities). Lives on `user_settings`, not
    // `profiles` (see the `20260718000000_user_settings_location_sharing`
    // migration) — a missing row reads as DEFAULT true (sharing on),
    // matching that column's default.

    func fetchLocationSharing() async throws -> Bool {
        let userID = try await requireUserID()
        struct Row: Decodable {
            let locationSharingEnabled: Bool
            enum CodingKeys: String, CodingKey {
                case locationSharingEnabled = "location_sharing_enabled"
            }
        }
        let rows: [Row] = try await supabase
            .from("user_settings")
            .select("location_sharing_enabled")
            .eq("user_id", value: userID)
            .execute()
            .value
        return rows.first?.locationSharingEnabled ?? true
    }

    func updateLocationSharing(enabled: Bool) async throws {
        let userID = try await requireUserID()
        struct Upsert: Encodable { let user_id: UUID; let location_sharing_enabled: Bool }
        try await supabase
            .from("user_settings")
            .upsert(Upsert(user_id: userID, location_sharing_enabled: enabled), onConflict: "user_id")
            .execute()
    }

    // MARK: - Activity location
    //
    // Distinct from location sharing above: that one gates exact spot
    // pins on the Crew map. This one gates whether the already-vague
    // "City, ST" label (see LocationService) shows on the user's own
    // activity feed posts — see ActivityService.fetchHomeFeed, which
    // reads this per-actor to decide whether to show a post's place text.
    //
    // Lives on `user_settings`, not `profiles` (see the
    // `20260717000000_user_settings` migration) — a missing row means the
    // user has never touched settings, which reads the same as the old
    // column's DEFAULT false.

    func fetchActivityLocationEnabled() async throws -> Bool {
        let userID = try await requireUserID()
        struct Row: Decodable {
            let activityLocationEnabled: Bool
            enum CodingKeys: String, CodingKey {
                case activityLocationEnabled = "activity_location_enabled"
            }
        }
        let rows: [Row] = try await supabase
            .from("user_settings")
            .select("activity_location_enabled")
            .eq("user_id", value: userID)
            .execute()
            .value
        return rows.first?.activityLocationEnabled ?? false
    }

    /// Upsert, not update — the first settings write for a user creates
    /// their `user_settings` row (see the migration's doc comment; there's
    /// no trigger backfilling one at signup the way `profiles` gets one).
    /// Only touches this one column on conflict; supabase-swift's
    /// `.upsert()` sets exactly the columns present in the payload, so an
    /// existing row's other settings are left alone.
    func updateActivityLocationEnabled(_ enabled: Bool) async throws {
        let userID = try await requireUserID()
        struct Upsert: Encodable { let user_id: UUID; let activity_location_enabled: Bool }
        try await supabase
            .from("user_settings")
            .upsert(Upsert(user_id: userID, activity_location_enabled: enabled), onConflict: "user_id")
            .execute()
    }

    // MARK: - Spot streak
    //
    // `current_streak` is a maintained counter on `user_settings`, updated
    // by the `trg_update_spot_streak` DB trigger whenever a spot is
    // inserted (see the `20260723000000_spot_streaks` migration) — never
    // written from the client. A missing row means no spot posted yet, so
    // reads as 0.

    func fetchCurrentStreak() async throws -> Int {
        let userID = try await requireUserID()
        struct Row: Decodable {
            let currentStreak: Int
            enum CodingKeys: String, CodingKey {
                case currentStreak = "current_streak"
            }
        }
        let rows: [Row] = try await supabase
            .from("user_settings")
            .select("current_streak")
            .eq("user_id", value: userID)
            .execute()
            .value
        return rows.first?.currentStreak ?? 0
    }

    // MARK: - Stats privacy

    /// Whether `id`'s Spotted/Cars/Friends stats and garage are visible to
    /// other users. Takes an arbitrary id (unlike `fetchLocationSharing`,
    /// which is always the signed-in user) since this is read for whoever's
    /// profile preview is being shown, not just the caller's own. Same
    /// missing-row-means-default rule as `fetchActivityLocationEnabled`.
    func fetchStatsPrivacy(id: UUID) async throws -> Bool {
        struct Row: Decodable {
            let statsPrivate: Bool
            enum CodingKeys: String, CodingKey {
                case statsPrivate = "stats_private"
            }
        }
        let rows: [Row] = try await supabase
            .from("user_settings")
            .select("stats_private")
            .eq("user_id", value: id)
            .execute()
            .value
        return rows.first?.statsPrivate ?? false
    }

    func updateStatsPrivacy(enabled: Bool) async throws {
        let userID = try await requireUserID()
        struct Upsert: Encodable { let user_id: UUID; let stats_private: Bool }
        try await supabase
            .from("user_settings")
            .upsert(Upsert(user_id: userID, stats_private: enabled), onConflict: "user_id")
            .execute()
    }

    // MARK: - Notification preferences
    //
    // Category toggles covering the 3 groups Settings exposes today.
    // car_spotted/group_invite/group_request_accepted aren't gated by any
    // of these and always deliver — see NotificationService.dispatch's
    // category mapping for the exact type→column list.

    func fetchNotificationPreferences() async throws -> NotificationPreferences {
        let userID = try await requireUserID()
        let rows: [NotificationPreferences] = try await supabase
            .from("user_settings")
            .select("game_notifications_enabled, friend_notifications_enabled, spot_engagement_notifications_enabled")
            .eq("user_id", value: userID)
            .execute()
            .value
        return rows.first ?? .defaults
    }

    func updateGameNotificationsEnabled(_ enabled: Bool) async throws {
        let userID = try await requireUserID()
        struct Upsert: Encodable { let user_id: UUID; let game_notifications_enabled: Bool }
        try await supabase
            .from("user_settings")
            .upsert(Upsert(user_id: userID, game_notifications_enabled: enabled), onConflict: "user_id")
            .execute()
    }

    func updateFriendNotificationsEnabled(_ enabled: Bool) async throws {
        let userID = try await requireUserID()
        struct Upsert: Encodable { let user_id: UUID; let friend_notifications_enabled: Bool }
        try await supabase
            .from("user_settings")
            .upsert(Upsert(user_id: userID, friend_notifications_enabled: enabled), onConflict: "user_id")
            .execute()
    }

    func updateSpotEngagementNotificationsEnabled(_ enabled: Bool) async throws {
        let userID = try await requireUserID()
        struct Upsert: Encodable { let user_id: UUID; let spot_engagement_notifications_enabled: Bool }
        try await supabase
            .from("user_settings")
            .upsert(Upsert(user_id: userID, spot_engagement_notifications_enabled: enabled), onConflict: "user_id")
            .execute()
    }

    // MARK: - Username

    /// Whether `username` is free to take (case-sensitive exact match), ignoring
    /// the current user's own row so re-saving the same username doesn't fail.
    func isUsernameAvailable(_ username: String) async throws -> Bool {
        let userID = try await requireUserID()
        let response = try await supabase
            .from("profiles")
            .select("id", head: true, count: .exact)
            .eq("username", value: username)
            .neq("id", value: userID)
            .execute()
        return (response.count ?? 0) == 0
    }

    /// Sets the current user's username. `profiles.username` is `unique`, so a
    /// collision (e.g. a race with another signup) surfaces as `.usernameTaken`
    /// instead of the raw Postgres error.
    @discardableResult
    func updateUsername(_ username: String) async throws -> Profile {
        let userID = try await requireUserID()
        do {
            return try await supabase
                .from("profiles")
                .update(["username": username])
                .eq("id", value: userID)
                .single()
                .execute()
                .value
        } catch let error as PostgrestError where error.code == "23505" {
            throw UserServiceError.usernameTaken
        }
    }

    // MARK: - OAuth metadata

    /// Best-effort display name from the current session's OAuth metadata
    /// (Google/Apple populate `full_name` or `name` on `user_metadata`) — used
    /// to pre-fill Step 2 of onboarding so Google/Apple sign-ups don't have
    /// to retype a name the provider already gave us. `nil` for email/password
    /// signups, which never get this metadata.
    func oauthDisplayName() async -> String? {
        guard let metadata = try? await supabase.auth.session.user.userMetadata else { return nil }
        let fullName = metadata["full_name"]?.stringValue ?? metadata["name"]?.stringValue
        let trimmed = fullName?.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed?.isEmpty == false ? trimmed : nil
    }

    // MARK: - Referral

    /// Sets `referrer_id` on the current user's profile — called once, right
    /// after signup, from the pending id `ReferralService` captured off an
    /// incoming invite/profile link. `referrer_id` is nullable and unset by
    /// default (no invite link opened), so this is only called when a
    /// pending id actually exists; not part of the trigger-created row.
    func setReferrer(_ referrerID: UUID) async throws {
        let userID = try await requireUserID()
        try await supabase
            .from("profiles")
            .update(["referrer_id": referrerID.uuidString])
            .eq("id", value: userID)
            .execute()
    }

    // MARK: - Avatar

    /// Longest side an avatar is downscaled to before encoding. Avatars
    /// never render larger than ~72pt anywhere in the app (see `AvatarView`
    /// call sites) — 200px comfortably covers that at 3x Retina scale.
    /// Supabase Storage's Image Transformation add-on would otherwise
    /// resize server-side on download, but that's Pro-tier only and
    /// unavailable on this project (see `URL+SupabaseThumbnail.swift`), so
    /// this upload-time cap is what actually controls egress.
    private static let maxAvatarDimension: CGFloat = 200

    /// Uploads a new avatar to the `avatars` bucket at `<userID>/<filename>`
    /// (the RLS-required path convention), saves the public URL to
    /// `profiles.avatar_url`, and returns that URL string. `data` is
    /// downscaled and recompressed before it ever leaves the device — the
    /// caller's raw `PhotosPickerItem` bytes (often several MB at full
    /// camera resolution) never touch the network.
    @discardableResult
    func uploadAvatar(_ data: Data, filename: String = "avatar.jpg") async throws -> String {
        let userID = try await requireUserID()

        guard let sourceImage = UIImage(data: data) else {
            throw UserServiceError.imageEncodingFailed
        }
        let scaled = Self.resized(sourceImage, maxDimension: Self.maxAvatarDimension)
        guard let compressedData = scaled.jpegData(compressionQuality: 0.7) else {
            throw UserServiceError.imageEncodingFailed
        }

        let path = "\(userID.uuidString.lowercased())/\(filename)"

        // upsert so re-uploading overwrites the same object instead of erroring.
        try await supabase.storage
            .from(bucket)
            .upload(
                path,
                data: compressedData,
                options: FileOptions(contentType: "image/jpeg", upsert: true)
            )

        // Public bucket → build a stable public URL. Append a cache-buster so
        // the UI reloads the new image even though the path is unchanged.
        let publicURL = try supabase.storage.from(bucket).getPublicURL(path: path)
        let urlString = "\(publicURL.absoluteString)?t=\(Int(Date().timeIntervalSince1970))"

        try await supabase
            .from("profiles")
            .update(["avatar_url": urlString])
            .eq("id", value: userID)
            .execute()

        return urlString
    }

    /// Same approach as `StorageService.resized` — redrawing into a fresh
    /// bitmap (rather than resizing in place) also strips EXIF/location
    /// metadata the original `UIImage` would otherwise carry through to
    /// Storage. `maxDimension` bounds the longest side, so this works for
    /// both portrait and landscape source photos even though avatars
    /// render as a square — `AvatarView` crops to a circle client-side.
    private static func resized(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let longestSide = max(image.size.width, image.size.height)
        guard longestSide > maxDimension else { return image }

        let scale = maxDimension / longestSide
        let newSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: newSize, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: newSize))
        }
    }
}

enum UserServiceError: LocalizedError {
    case usernameTaken
    case imageEncodingFailed

    var errorDescription: String? {
        switch self {
        case .usernameTaken: return "That username is already taken."
        case .imageEncodingFailed: return "Couldn't prepare the photo for upload."
        }
    }
}
