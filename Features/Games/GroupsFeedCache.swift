import Foundation

/// Disk-cached snapshot of the Groups list, group invites, and friends list
/// backing `GamesView`'s Groups section — written by `GroupsViewModel
/// .performLoad()` and read synchronously at init, same stale-while-
/// revalidate pattern as `HomeFeedSnapshot`/`GarageFeedSnapshot` — see
/// `JSONDiskCache`. `Group`/`GroupInvite`/`Profile` are already `Codable`
/// Supabase-row DTOs, and `GroupDisplayItem` is a plain view-layer
/// aggregate, so this needs no extra mapping layer.
struct GroupsFeedSnapshot: Codable {
    let groups: [GroupDisplayItem]
    let groupInvites: [GroupInvite]
    let acceptedFriends: [Profile]

    private static func cacheKey(userID: UUID) -> String { "groups-\(userID.uuidString)" }

    static func load(userID: UUID) async -> GroupsFeedSnapshot? {
        await JSONDiskCache.shared.load(GroupsFeedSnapshot.self, key: cacheKey(userID: userID))
    }

    func save(userID: UUID) {
        JSONDiskCache.shared.save(self, key: Self.cacheKey(userID: userID))
    }

    /// Called by `AuthService.signOut()` — see `HomeFeedSnapshot.clear(userID:)`.
    static func clear(userID: UUID) {
        JSONDiskCache.shared.clear(key: cacheKey(userID: userID))
    }
}
