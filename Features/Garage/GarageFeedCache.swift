import Foundation

/// Disk-cached snapshot of the signed-in user's own garage — owned cars,
/// dream cars, and the total spotted/friends counts — written by
/// `GarageViewModel.loadOwnGarage()` and read synchronously at init so the
/// Garage tab paints last-known content on frame 1 instead of a loading
/// spinner. Same stale-while-revalidate pattern as `HomeFeedSnapshot` — see
/// `JSONDiskCache`.
///
/// Does NOT include the Spotted grid itself — that's `GarageSpotsSnapshot`
/// below, cached and loaded separately since the Spotted tab's data is now
/// fetched lazily (only once the user actually opens that tab) rather than
/// as part of this eager launch-time load.
///
/// Only ever covers the signed-in user's own garage (`targetUserID == nil`
/// in `GarageViewModel`) — the other-user profile-preview path always
/// fetches fresh, since that data isn't the caller's own and shouldn't
/// linger on-disk keyed by the *viewer's* id.
struct GarageFeedSnapshot: Codable {
    let profile: Profile
    let ownedCars: [GarageCar]
    let dreamCars: [GarageCar]
    let spotsCount: Int
    let friendsCount: Int

    private static func cacheKey(userID: UUID) -> String { "garage-\(userID.uuidString)" }

    static func load(userID: UUID) async -> GarageFeedSnapshot? {
        await JSONDiskCache.shared.load(GarageFeedSnapshot.self, key: cacheKey(userID: userID))
    }

    func save(userID: UUID) {
        JSONDiskCache.shared.save(self, key: Self.cacheKey(userID: userID))
    }

    /// Called by `AuthService.signOut()` — see `HomeFeedSnapshot.clear(userID:)`.
    static func clear(userID: UUID) {
        JSONDiskCache.shared.clear(key: cacheKey(userID: userID))
    }
}

/// Disk-cached snapshot of the Spotted tab's grid — the most recent page
/// (`GarageService.spotsPageSize`, 9) of the signed-in user's own spots,
/// plus their like/comment state — written by `GarageViewModel
/// .loadSpottedCars()` and read the first time the Spotted tab is opened so
/// the grid paints last-known content on frame 1 (Nuke handles the
/// thumbnails themselves instantly from its own disk cache) while a fresh
/// fetch runs in the background. Same stale-while-revalidate pattern as
/// `GarageFeedSnapshot`, just scoped to this one lazily-loaded tab instead
/// of the eager launch-time load.
struct GarageSpotsSnapshot: Codable {
    let spots: [Spot]
    let likeSummaries: [UUID: SpotLikeSummary]
    let activityIDsBySpot: [UUID: UUID]
    let commentCounts: [UUID: Int]

    private static func cacheKey(userID: UUID) -> String { "garage-spots-\(userID.uuidString)" }

    static func load(userID: UUID) async -> GarageSpotsSnapshot? {
        await JSONDiskCache.shared.load(GarageSpotsSnapshot.self, key: cacheKey(userID: userID))
    }

    func save(userID: UUID) {
        JSONDiskCache.shared.save(self, key: Self.cacheKey(userID: userID))
    }

    /// Called by `AuthService.signOut()` — see `HomeFeedSnapshot.clear(userID:)`.
    static func clear(userID: UUID) {
        JSONDiskCache.shared.clear(key: cacheKey(userID: userID))
    }
}
