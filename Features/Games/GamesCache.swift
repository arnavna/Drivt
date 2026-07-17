import Foundation

/// Disk-cached snapshot of the Games tab's featured (active) game card —
/// the game itself (its `endsAt` is what drives the countdown timer label,
/// see `Game.timeRemainingLabel`), its leaderboard, and its recent
/// qualifying spots — written by `GamesViewModel.performLoad()` and read at
/// init so the featured card + leaderboard render on frame 1 instead of the
/// "Loading…" spinner. Same stale-while-revalidate pattern as
/// `HomeFeedSnapshot` — see `JSONDiskCache`. `nil` game means "no active
/// game" was the last-known state, same as `GamesViewModel.featuredGame`.
struct FeaturedGameSnapshot: Codable {
    let game: Game?
    let leaderboard: [GameLeaderboardEntry]
    let recentSpots: [GameQualifyingSpot]
    let activityIDsBySpot: [UUID: UUID]

    private static func cacheKey(userID: UUID) -> String { "games-featured-\(userID.uuidString)" }

    static func load(userID: UUID) async -> FeaturedGameSnapshot? {
        await JSONDiskCache.shared.load(FeaturedGameSnapshot.self, key: cacheKey(userID: userID))
    }

    func save(userID: UUID) {
        JSONDiskCache.shared.save(self, key: Self.cacheKey(userID: userID))
    }

    /// Called by `AuthService.signOut()` — see `HomeFeedSnapshot.clear(userID:)`.
    static func clear(userID: UUID) {
        JSONDiskCache.shared.clear(key: cacheKey(userID: userID))
    }
}

/// Disk-cached snapshot of one game's full detail screen (`ActiveGameView`)
/// — game metadata/countdown, leaderboard, participants, and recent
/// qualifying spots — written by `ActiveGameViewModel.load()` and read at
/// init so the screen paints last-known content on frame 1.
///
/// Keyed by `gameID` alone, not the viewer's user id — unlike Home/Garage/
/// Groups/Map (per-viewer feeds), a game's leaderboard/participants/spots
/// are the same shared state for every participant looking at it, so every
/// participant's device converges on the same cache entry for a given game
/// rather than needing its own copy.
struct GameDetailsSnapshot: Codable {
    let game: Game
    let leaderboard: [GameLeaderboardEntry]
    let participants: [GameParticipantProfile]
    let recentSpots: [GameQualifyingSpot]
    let activityIDsBySpot: [UUID: UUID]

    private static func cacheKey(gameID: UUID) -> String { "game-details-\(gameID.uuidString)" }

    static func load(gameID: UUID) async -> GameDetailsSnapshot? {
        await JSONDiskCache.shared.load(GameDetailsSnapshot.self, key: cacheKey(gameID: gameID))
    }

    func save(gameID: UUID) {
        JSONDiskCache.shared.save(self, key: Self.cacheKey(gameID: gameID))
    }

    /// Called when a game is deleted/left so a stale detail screen can never
    /// resurface after the underlying game is gone.
    static func clear(gameID: UUID) {
        JSONDiskCache.shared.clear(key: cacheKey(gameID: gameID))
    }
}
