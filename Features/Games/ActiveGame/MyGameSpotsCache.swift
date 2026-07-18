import Foundation

/// Disk-cached snapshot of one game's claimed-spot list for a single scope,
/// written by `MySpotsViewModel.load()` and read at init/scope-switch so
/// "Game Spots" paints last-known rows immediately instead of holding a
/// full-screen spinner for a network round-trip — see `JSONDiskCache`.
///
/// A purpose-built `Codable` DTO rather than making `MyGameSpotEntry` (and
/// its nested summaries) `Codable`: those are `Decodable`-only view models
/// mirroring a Supabase join, and this keeps the on-disk shape decoupled
/// from them — same reasoning as `HomeFeedSnapshot` / `MapPinsSnapshot`.
///
/// Keyed by `userID` **and** `gameID` **and** `scope`, unlike the per-user
/// singleton snapshots (`HomeFeedSnapshot` et al.): a user has many games ×
/// two scopes, so there's no single enumerable key to wipe on sign-out.
/// Embedding `userID` in the key instead preserves the same safety
/// guarantee those caches get from `clear(userID:)` — a different account
/// computes a different key and can never read back this file — so a
/// per-game file simply lingering in `Caches/` after sign-out is harmless
/// (OS-evictable), and there is deliberately no `clear` call in
/// `AuthService.signOut()` for it.
struct MyGameSpotsSnapshot: Codable {
    struct CachedEntry: Codable {
        let id: UUID
        let pointsCounted: Int
        let createdAt: Date
        let spotID: UUID
        let userID: UUID
        let spot: CachedSpot
        let carDefinition: CachedCarDefinition?
        let spotter: CachedSpotter

        struct CachedSpot: Codable {
            let make: String
            let model: String
            let imageURL: String?
            let note: String?

            init(_ s: MyGameSpotEntry.SpotSummary) {
                make = s.make
                model = s.model
                imageURL = s.imageURL
                note = s.note
            }
            func toSummary() -> MyGameSpotEntry.SpotSummary {
                MyGameSpotEntry.SpotSummary(make: make, model: model, imageURL: imageURL, note: note)
            }
        }

        struct CachedCarDefinition: Codable {
            let rarityTier: RarityTier
            let productionStartYear: Int?
            let topSpeedMph: Int?

            init(_ d: MyGameSpotEntry.CarDefinitionSummary) {
                rarityTier = d.rarityTier
                productionStartYear = d.productionStartYear
                topSpeedMph = d.topSpeedMph
            }
            func toSummary() -> MyGameSpotEntry.CarDefinitionSummary {
                MyGameSpotEntry.CarDefinitionSummary(
                    rarityTier: rarityTier,
                    productionStartYear: productionStartYear,
                    topSpeedMph: topSpeedMph
                )
            }
        }

        struct CachedSpotter: Codable {
            let displayName: String?
            let username: String?

            init(_ s: MyGameSpotEntry.SpotterSummary) {
                displayName = s.displayName
                username = s.username
            }
            func toSummary() -> MyGameSpotEntry.SpotterSummary {
                MyGameSpotEntry.SpotterSummary(displayName: displayName, username: username)
            }
        }

        init(_ entry: MyGameSpotEntry) {
            id = entry.id
            pointsCounted = entry.pointsCounted
            createdAt = entry.createdAt
            spotID = entry.spotID
            userID = entry.userID
            spot = CachedSpot(entry.spot)
            carDefinition = entry.carDefinition.map(CachedCarDefinition.init)
            spotter = CachedSpotter(entry.spotter)
        }

        func toEntry() -> MyGameSpotEntry {
            MyGameSpotEntry(
                id: id,
                pointsCounted: pointsCounted,
                createdAt: createdAt,
                spotID: spotID,
                userID: userID,
                spot: spot.toSummary(),
                carDefinition: carDefinition?.toSummary(),
                spotter: spotter.toSummary()
            )
        }
    }

    let entries: [CachedEntry]
    /// The `car_spots.id → activities.id` map the view needs to open a
    /// commentable detail sheet — cached alongside the rows so a hydrated
    /// list is immediately tappable, not just after the network resolves.
    let activityIDsBySpot: [UUID: UUID]

    /// Stable per-scope key fragment. `GameService.GameSpotsScope` is a plain
    /// `Hashable` enum with no `rawValue`; mapping it here (rather than adding
    /// a raw value to the service-layer type) keeps the string the cache is
    /// keyed on owned by the cache.
    private static func scopeKey(_ scope: GameService.GameSpotsScope) -> String {
        switch scope {
        case .mine: return "mine"
        case .everyone: return "everyone"
        }
    }

    private static func cacheKey(userID: UUID, gameID: UUID, scope: GameService.GameSpotsScope) -> String {
        "game-spots-\(userID.uuidString)-\(gameID.uuidString)-\(scopeKey(scope))"
    }

    static func load(userID: UUID, gameID: UUID, scope: GameService.GameSpotsScope) async -> MyGameSpotsSnapshot? {
        await JSONDiskCache.shared.load(MyGameSpotsSnapshot.self, key: cacheKey(userID: userID, gameID: gameID, scope: scope))
    }

    func save(userID: UUID, gameID: UUID, scope: GameService.GameSpotsScope) {
        JSONDiskCache.shared.save(self, key: Self.cacheKey(userID: userID, gameID: gameID, scope: scope))
    }
}
