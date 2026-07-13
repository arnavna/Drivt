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

        return try await supabase
            .from("profiles")
            .update(changes)
            .eq("id", value: userID)
            .single()
            .execute()
            .value
    }

    // MARK: - Location sharing

    func fetchLocationSharing() async throws -> Bool {
        let userID = try await requireUserID()
        struct Row: Decodable {
            let locationSharingEnabled: Bool
            enum CodingKeys: String, CodingKey {
                case locationSharingEnabled = "location_sharing_enabled"
            }
        }
        let row: Row = try await supabase
            .from("profiles")
            .select("location_sharing_enabled")
            .eq("id", value: userID)
            .single()
            .execute()
            .value
        return row.locationSharingEnabled
    }

    func updateLocationSharing(enabled: Bool) async throws {
        let userID = try await requireUserID()
        try await supabase
            .from("profiles")
            .update(["location_sharing_enabled": enabled])
            .eq("id", value: userID)
            .execute()
    }

    // MARK: - Activity location
    //
    // Distinct from location sharing above: that one gates exact spot
    // pins on the Crew map. This one gates whether the already-vague
    // "City, ST" label (see LocationService) shows on the user's own
    // activity feed posts — see ActivityService.fetchHomeFeed, which
    // reads this per-actor to decide whether to show a post's place text.

    func fetchActivityLocationEnabled() async throws -> Bool {
        let userID = try await requireUserID()
        struct Row: Decodable {
            let activityLocationEnabled: Bool
            enum CodingKeys: String, CodingKey {
                case activityLocationEnabled = "activity_location_enabled"
            }
        }
        let row: Row = try await supabase
            .from("profiles")
            .select("activity_location_enabled")
            .eq("id", value: userID)
            .single()
            .execute()
            .value
        return row.activityLocationEnabled
    }

    func updateActivityLocationEnabled(_ enabled: Bool) async throws {
        let userID = try await requireUserID()
        try await supabase
            .from("profiles")
            .update(["activity_location_enabled": enabled])
            .eq("id", value: userID)
            .execute()
    }

    // MARK: - Stats privacy

    /// Whether `id`'s Spotted/Cars/Friends stats and garage are visible to
    /// other users. Takes an arbitrary id (unlike `fetchLocationSharing`,
    /// which is always the signed-in user) since this is read for whoever's
    /// profile preview is being shown, not just the caller's own.
    func fetchStatsPrivacy(id: UUID) async throws -> Bool {
        struct Row: Decodable {
            let statsPrivate: Bool
            enum CodingKeys: String, CodingKey {
                case statsPrivate = "stats_private"
            }
        }
        let row: Row = try await supabase
            .from("profiles")
            .select("stats_private")
            .eq("id", value: id)
            .single()
            .execute()
            .value
        return row.statsPrivate
    }

    func updateStatsPrivacy(enabled: Bool) async throws {
        let userID = try await requireUserID()
        try await supabase
            .from("profiles")
            .update(["stats_private": enabled])
            .eq("id", value: userID)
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
