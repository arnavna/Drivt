import Foundation
import MapKit

/// Disk-cached snapshot of the map's own pins — the 25 most recently
/// created active pins (coordinates + the same minimal metadata
/// `MapPinMarker` carries), written by `MapActivityViewModel.loadMapPins()`
/// and read synchronously at init so pins populate the map on frame 1
/// while the network revalidates. Deliberately separate from
/// `MapDrawerSnapshot` — the map's pins and the drawer's feed are already
/// independent data (see `MapActivityViewModel.mapMarkers` vs.
/// `feedActivities`), so their caches stay independent too.
///
/// `CLLocationCoordinate2D` isn't `Codable`, so this stores `latitude`/
/// `longitude` as plain `Double`s rather than making `MapPinMarker` itself
/// conform — same reasoning as `HomeFeedSnapshot`'s purpose-built DTOs.
struct MapPinsSnapshot: Codable {
    struct CachedPin: Codable {
        let id: UUID
        let actorID: UUID
        let latitude: Double
        let longitude: Double
        let activityType: ActivityType
        let avatarURL: String?
        let displayName: String?
        let isCurrentUser: Bool

        init(_ marker: MapPinMarker) {
            id = marker.id
            actorID = marker.actorID
            latitude = marker.coordinate.latitude
            longitude = marker.coordinate.longitude
            activityType = marker.activityType
            avatarURL = marker.avatarURL
            displayName = marker.displayName
            isCurrentUser = marker.isCurrentUser
        }

        func toMarker() -> MapPinMarker {
            MapPinMarker(
                id: id,
                actorID: actorID,
                coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
                activityType: activityType,
                avatarURL: avatarURL,
                displayName: displayName,
                isCurrentUser: isCurrentUser
            )
        }
    }

    /// Most recent 25 pins, newest first — matches `cachedPinCount`.
    let pins: [CachedPin]

    /// How many pins the cache keeps — deliberately smaller than
    /// `mapMarkers`'s full 7-day, un-paginated window (see that property's
    /// doc): this cache only exists to paint *something* instantly on frame
    /// 1, not to be a full offline replica of the map.
    static let cachedPinCount = 25

    private static func cacheKey(userID: UUID) -> String { "map-pins-\(userID.uuidString)" }

    static func load(userID: UUID) async -> MapPinsSnapshot? {
        await JSONDiskCache.shared.load(MapPinsSnapshot.self, key: cacheKey(userID: userID))
    }

    func save(userID: UUID) {
        JSONDiskCache.shared.save(self, key: Self.cacheKey(userID: userID))
    }

    /// Called by `AuthService.signOut()` — see `HomeFeedSnapshot.clear(userID:)`.
    static func clear(userID: UUID) {
        JSONDiskCache.shared.clear(key: cacheKey(userID: userID))
    }
}

// MARK: - Drawer snapshot

/// Disk-cached snapshot of the activity drawer's first page — still exactly
/// `ActivityService.mapActivityPageSize` (5) items, unchanged from today's
/// pagination — written by `MapActivityViewModel.loadFeedActivities()` and
/// read synchronously at init so the drawer shows last-known content on
/// frame 1. Separate cache/key from `MapPinsSnapshot` — see its doc.
struct MapDrawerSnapshot: Codable {
    /// Purpose-built mirror of `MapActivityPin` — its own `spotActivity`
    /// (a `SpotActivity`) isn't `Codable`, so this flattens the same fields
    /// `HomeFeedSnapshot.CachedSpotActivity` does, scoped locally rather
    /// than shared across features (matches `MapPinMarker`'s own doc: "a
    /// purpose-built join projection, not a reuse of the full model").
    struct CachedPin: Codable {
        let id: UUID
        let latitude: Double
        let longitude: Double
        let isCurrentUser: Bool
        let spot: Spot
        let actorID: UUID
        let personName: String
        let avatarURL: String?
        let timeAgo: String
        let likeSummary: SpotLikeSummary
        let commentCount: Int

        init(_ pin: MapActivityPin) {
            id = pin.id
            latitude = pin.coordinate.latitude
            longitude = pin.coordinate.longitude
            isCurrentUser = pin.isCurrentUser
            spot = pin.spotActivity.spot
            actorID = pin.spotActivity.actorID
            personName = pin.spotActivity.personName
            avatarURL = pin.spotActivity.avatarURL
            timeAgo = pin.spotActivity.timeAgo
            likeSummary = pin.likeSummary
            commentCount = pin.commentCount
        }

        func toPin() -> MapActivityPin {
            MapActivityPin(
                id: id,
                coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
                isCurrentUser: isCurrentUser,
                spotActivity: SpotActivity(
                    id: id,
                    spot: spot,
                    actorID: actorID,
                    personName: personName,
                    avatarURL: avatarURL,
                    timeAgo: timeAgo
                ),
                likeSummary: likeSummary,
                commentCount: commentCount
            )
        }
    }

    /// Page 0 only — `ActivityService.mapActivityPageSize` (5) items.
    let pins: [CachedPin]

    private static func cacheKey(userID: UUID) -> String { "map-drawer-\(userID.uuidString)" }

    static func load(userID: UUID) async -> MapDrawerSnapshot? {
        await JSONDiskCache.shared.load(MapDrawerSnapshot.self, key: cacheKey(userID: userID))
    }

    func save(userID: UUID) {
        JSONDiskCache.shared.save(self, key: Self.cacheKey(userID: userID))
    }

    /// Called by `AuthService.signOut()` — see `HomeFeedSnapshot.clear(userID:)`.
    static func clear(userID: UUID) {
        JSONDiskCache.shared.clear(key: cacheKey(userID: userID))
    }
}
