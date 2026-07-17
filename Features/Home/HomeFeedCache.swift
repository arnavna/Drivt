import Foundation

/// Disk-cached snapshot of Home's first-page text data, written by
/// `HomeViewModel.performLoadHomeFeed()` and read synchronously at init so
/// the screen paints last-known content on frame 1 — see `JSONDiskCache`.
///
/// A purpose-built `Codable` DTO rather than making `ActivityItem`/
/// `SpotActivity`/`GameWinActivity`/`PersonRef`/`LeaderboardEntry` Codable
/// directly: those are view-facing models shared across the app, and this
/// keeps the on-disk cache shape (and any future migration of it) decoupled
/// from them.
struct HomeFeedSnapshot: Codable {
    struct CachedPersonRef: Codable {
        let id: UUID
        let name: String
        let avatarURL: String?

        init(_ ref: PersonRef) {
            id = ref.id
            name = ref.name
            avatarURL = ref.avatarURL
        }
        func toPersonRef() -> PersonRef { PersonRef(id: id, name: name, avatarURL: avatarURL) }
    }

    struct CachedSpotActivity: Codable {
        let id: UUID
        let spot: Spot
        let actorID: UUID
        let personName: String
        let avatarURL: String?
        let timeAgo: String

        init(_ activity: SpotActivity) {
            id = activity.id
            spot = activity.spot
            actorID = activity.actorID
            personName = activity.personName
            avatarURL = activity.avatarURL
            timeAgo = activity.timeAgo
        }
        func toSpotActivity() -> SpotActivity {
            SpotActivity(id: id, spot: spot, actorID: actorID, personName: personName, avatarURL: avatarURL, timeAgo: timeAgo)
        }
    }

    struct CachedGameWinActivity: Codable {
        let id: UUID
        let winner: CachedPersonRef
        let otherPlayers: [CachedPersonRef]
        let timeAgo: String

        init(_ activity: GameWinActivity) {
            id = activity.id
            winner = CachedPersonRef(activity.winner)
            otherPlayers = activity.otherPlayers.map(CachedPersonRef.init)
            timeAgo = activity.timeAgo
        }
        func toGameWinActivity() -> GameWinActivity {
            GameWinActivity(id: id, winner: winner.toPersonRef(), otherPlayers: otherPlayers.map { $0.toPersonRef() }, timeAgo: timeAgo)
        }
    }

    enum CachedActivityItem: Codable {
        case spot(CachedSpotActivity)
        case gameWin(CachedGameWinActivity)

        init(_ item: ActivityItem) {
            switch item {
            case .spot(let activity): self = .spot(CachedSpotActivity(activity))
            case .gameWin(let activity): self = .gameWin(CachedGameWinActivity(activity))
            }
        }
        func toActivityItem() -> ActivityItem {
            switch self {
            case .spot(let cached): return .spot(cached.toSpotActivity())
            case .gameWin(let cached): return .gameWin(cached.toGameWinActivity())
            }
        }
    }

    struct CachedLeaderboardEntry: Codable {
        let rank: Int
        let name: String
        let points: Int
        let isCurrentUser: Bool
        let userID: UUID?

        init(_ entry: LeaderboardEntry) {
            rank = entry.rank
            name = entry.name
            points = entry.points
            isCurrentUser = entry.isCurrentUser
            userID = entry.userID
        }
        func toLeaderboardEntry() -> LeaderboardEntry {
            LeaderboardEntry(rank: rank, name: name, points: points, isCurrentUser: isCurrentUser, userID: userID)
        }
    }

    let activities: [CachedActivityItem]
    let profile: Profile
    let dailyDriverCar: GarageCar?
    let activeGame: Game?
    let activeGameLeaderboard: [CachedLeaderboardEntry]

    private static func cacheKey(userID: UUID) -> String { "home-feed-\(userID.uuidString)" }

    static func load(userID: UUID) async -> HomeFeedSnapshot? {
        await JSONDiskCache.shared.load(HomeFeedSnapshot.self, key: cacheKey(userID: userID))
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
