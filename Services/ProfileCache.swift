import Foundation

/// Disk-cached copy of the signed-in user's own `Profile`, written whenever
/// `RootView`'s startup fetch succeeds and read as a fallback when it can't
/// reach the network at all — see `RootView`'s `.task(id:)`. Without this,
/// a returning user with a valid, locally cached session but zero
/// connectivity has no way to ever resolve `profile`, and the startup
/// splash (`authenticatedContent`) never dismisses since it's gated on
/// `profile` being non-nil. `Profile` is already `Codable`, so this is a
/// thin wrapper around `JSONDiskCache` — same pattern as `HomeFeedSnapshot`.
enum ProfileCache {
    private static func cacheKey(userID: UUID) -> String { "profile-\(userID.uuidString)" }

    static func load(userID: UUID) async -> Profile? {
        await JSONDiskCache.shared.load(Profile.self, key: cacheKey(userID: userID))
    }

    static func save(_ profile: Profile, userID: UUID) {
        JSONDiskCache.shared.save(profile, key: cacheKey(userID: userID))
    }
}
