import Foundation

/// Disk-cached snapshot of Home's friend-relations state (suggested friends
/// carousel + incoming requests), written by `HomeSocialViewModel` and read
/// synchronously at init so those lists hydrate instantly on frame 1 — see
/// `JSONDiskCache` and `HomeFeedSnapshot` for the same pattern.
struct SocialRelationsSnapshot: Codable {
    let suggestedFriends: [Profile]
    let incomingRequests: [IncomingRequest]

    private static func cacheKey(userID: UUID) -> String { "social-relations-\(userID.uuidString)" }

    static func load(userID: UUID) async -> SocialRelationsSnapshot? {
        await JSONDiskCache.shared.load(SocialRelationsSnapshot.self, key: cacheKey(userID: userID))
    }

    func save(userID: UUID) {
        JSONDiskCache.shared.save(self, key: Self.cacheKey(userID: userID))
    }

    /// Called by `AuthService.signOut()` so a cache written under one
    /// account can never be read back for a different one signing in on the
    /// same device.
    static func clear(userID: UUID) {
        JSONDiskCache.shared.clear(key: cacheKey(userID: userID))
    }
}
