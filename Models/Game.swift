import Foundation

/// Free-text on the `games` table (not a hardcoded single-value check) so
/// future game types don't need a migration to add — v1 only ever
/// creates `.spotRace`.
enum GameType: String, Codable, Sendable, Equatable {
    case spotRace = "spot_race"
}

/// How a `Game` is won. Each case requires its own configuration on the
/// `games` row (enforced by a check constraint per case in the migration)
/// — see `Game.targetRarityTier`/`endsAt`.
///
/// `first_to_specific_car` (targeting `targetCarMake`/`targetCarModel`) was
/// replaced by `first_to_rarity` — product decision: target a rarity tier,
/// not one specific model, since "first to spot a specific car" often just
/// never completed at all (see `GameProgressService.qualifies`'s old
/// exact-match requirement). `first_to_points` was never shipped either —
/// see `games_win_condition_check` in the games migration. The now-unused
/// `target_points`/`target_car_make`/`target_car_model` columns are left in
/// place (unused, harmless) rather than dropped, same as before.
enum GameWinCondition: String, Codable, Sendable, CaseIterable, Equatable {
    case mostPointsByEndTime  = "most_points_by_end_time"
    case firstToSpecificRarity = "first_to_rarity"

    var displayName: String {
        switch self {
        case .mostPointsByEndTime:   return "Most points by end time"
        case .firstToSpecificRarity: return "First to spot a specific rarity"
        }
    }

    var shortDescription: String {
        switch self {
        case .mostPointsByEndTime:   return "Highest score when time runs out wins."
        case .firstToSpecificRarity: return "First verified spot at the target rarity wins."
        }
    }
}

/// Only meaningful for `.mostPointsByEndTime` games — a specific-rarity
/// game already ends on its first qualifying spot game-wide, so there's
/// never a second qualifying spot to repeat against either way. Set once
/// at creation (`StartGameFlowView`'s Mode picker), never changed after.
enum GameRepeatPolicy: String, Codable, Sendable, CaseIterable, Equatable {
    /// Standard — the original, default behavior. A car you've already
    /// scanned yourself doesn't earn you points again, but everyone
    /// plays independently; the same car can be claimed once per player.
    case perUser = "per_user"
    /// Challenge — once *any* participant claims a car, it's off-limits
    /// to everyone else in the game. First claim wins that car's points.
    case global

    var displayName: String {
        switch self {
        case .perUser: return "Standard"
        case .global:  return "Challenge"
        }
    }

    /// One-sentence explanation shown on the New Game screen — see
    /// `StartGameFlowView`'s mode description card.
    var shortDescription: String {
        switch self {
        case .perUser:
            return "Cars you've already spotted won't earn points again, but everyone plays independently."
        case .global:
            return "Once someone claims a car, it's off-limits to everyone else. First to spot it wins the points."
        }
    }
}

enum GameStatus: String, Codable, Sendable, Equatable {
    case active
    case completed
    case cancelled
}

/// Only value for now — private games only, per product decision. The
/// column exists so a real "public games" mode doesn't need a schema
/// change later.
enum GameVisibility: String, Codable, Sendable, Equatable {
    case `private`
}

/// A row in `games`. Which of `endsAt`/`targetPoints`/`targetRarityTier`/
/// (`targetCarMake` + `targetCarModel`) is populated depends on
/// `winCondition` — see the check constraints in the games migration.
struct Game: Codable, Identifiable, Sendable, Equatable {
    let id: UUID
    let creatorID: UUID
    var groupID: UUID?
    var title: String
    var gameType: GameType
    var winCondition: GameWinCondition
    var repeatPolicy: GameRepeatPolicy
    var status: GameStatus
    var visibility: GameVisibility
    let startsAt: Date
    var endsAt: Date?
    var targetPoints: Int?
    var targetRarityTier: RarityTier?
    var targetCarMake: String?
    var targetCarModel: String?
    var winnerUserID: UUID?
    var completedAt: Date?
    let createdAt: Date
    var updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case creatorID   = "creator_id"
        case groupID     = "group_id"
        case title
        case gameType    = "game_type"
        case winCondition = "win_condition"
        case repeatPolicy = "repeat_policy"
        case status
        case visibility
        case startsAt    = "starts_at"
        case endsAt      = "ends_at"
        case targetPoints = "target_points"
        case targetRarityTier = "target_rarity_tier"
        case targetCarMake  = "target_car_make"
        case targetCarModel = "target_car_model"
        case winnerUserID = "winner_user_id"
        case completedAt = "completed_at"
        case createdAt   = "created_at"
        case updatedAt   = "updated_at"
    }

    var isActive: Bool { status == .active }

    /// A short label describing the win condition's specific target, for
    /// display on the config summary / active game screen.
    var winConditionTargetLabel: String {
        switch winCondition {
        case .mostPointsByEndTime:
            return "Ends " + (endsAt.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "—")
        case .firstToSpecificRarity:
            return "First to spot: \(targetRarityTier?.displayName ?? "—")"
        }
    }

    /// `nil` for non-timed win conditions. Negative once time is up —
    /// callers should treat `<= 0` the same as "time's up."
    var timeRemaining: TimeInterval? {
        guard let endsAt else { return nil }
        return endsAt.timeIntervalSinceNow
    }

    var timeRemainingLabel: String? {
        guard let timeRemaining else { return nil }
        if timeRemaining <= 0 { return "Ended" }
        let totalMinutes = Int(timeRemaining / 60)
        let days = totalMinutes / (60 * 24)
        let hours = (totalMinutes % (60 * 24)) / 60
        let minutes = totalMinutes % 60
        if days > 0 { return "\(days)d \(hours)h" }
        if hours > 0 { return "\(hours)h \(minutes)m" }
        return "\(minutes)m"
    }
}

/// A row from the `game_leaderboard` view — every participant, with their
/// aggregate qualifying points for this game (0 if they haven't scored
/// yet, since the view is driven off participants, not entries).
struct GameLeaderboardEntry: Codable, Sendable, Equatable, Identifiable {
    let gameID: UUID
    let userID: UUID
    var displayName: String?
    var username: String?
    var participantStatus: GameParticipantStatus
    var joinedAt: Date?
    var totalPoints: Int
    var qualifyingSpotCount: Int
    var lastQualifyingSpotAt: Date?
    var avatarURL: String?

    var id: UUID { userID }

    var displayLabel: String { displayName ?? username ?? "Player" }

    enum CodingKeys: String, CodingKey {
        case gameID = "game_id"
        case userID = "user_id"
        case displayName = "display_name"
        case username
        case participantStatus = "participant_status"
        case joinedAt = "joined_at"
        case totalPoints = "total_points"
        case qualifyingSpotCount = "qualifying_spot_count"
        case lastQualifyingSpotAt = "last_qualifying_spot_at"
        case avatarURL = "avatar_url"
    }
}

/// A row from the `game_qualifying_spots` view — a qualifying spot with
/// enough detail (make/model/year/image/location/spotter) to render a
/// feed row. Sorting this list by `pointsCounted` client-side doubles as
/// "top spots" — no separate query needed.
struct GameQualifyingSpot: Codable, Sendable, Equatable, Identifiable {
    let entryID: UUID
    let gameID: UUID
    let spotID: UUID
    let userID: UUID
    var pointsCounted: Int
    var qualifiesForWinCondition: Bool
    let createdAt: Date
    var make: String
    var model: String
    var year: Int?
    var imageURL: String?
    var locationLabel: String?
    var displayName: String?
    var username: String?
    /// `nil` when the spot never matched a catalog entry — same "nothing
    /// to rate" exemption as everywhere else this app deals with
    /// `car_definition_id`. Just rarity for this row's own display (tier
    /// badge); `note`/`productionStartYear`/`topSpeedMph` below exist
    /// solely to feed `ActiveGameView.spotActivity(for:)`'s synthesized
    /// `Spot`, so the tap-through detail sheet (`ActivityCarSpotCard` +
    /// `SpotStatsView`) has real data instead of rendering blank.
    var rarityTier: RarityTier?
    /// Spotter-authored caption — same field as `Spot.note`. See above.
    var note: String?
    var productionStartYear: Int?
    var topSpeedMph: Int?

    var id: UUID { entryID }

    var spotterLabel: String { displayName ?? username ?? "Someone" }

    var displayTitle: String {
        if let year { return "\(year) \(make) \(model)" }
        return "\(make) \(model)"
    }

    enum CodingKeys: String, CodingKey {
        case entryID = "entry_id"
        case gameID = "game_id"
        case spotID = "spot_id"
        case userID = "user_id"
        case pointsCounted = "points_counted"
        case qualifiesForWinCondition = "qualifies_for_win_condition"
        case createdAt = "created_at"
        case make, model, year
        case imageURL = "image_url"
        case locationLabel = "location_label"
        case displayName = "display_name"
        case username
        case rarityTier = "rarity_tier"
        case note
        case productionStartYear = "production_start_year"
        case topSpeedMph = "top_speed_mph"
    }
}

/// A row from `game_spot_entries`, embedding the spot's own make/model/
/// photo (always present, even for a no-catalog-match spot), the
/// spotter's profile, and, if the spot matched a catalog entry, its
/// rarity tier — what "Your Spots" (`MySpotsView`) reads, for either the
/// Mine or Everyone scope (see `GameService.fetchClaimedSpots`). Unlike
/// `GameQualifyingSpot` (the `game_qualifying_spots` view, capped at a
/// handful of recent rows for a feed), this returns *everything* claimed
/// in the requested scope — meant to be sorted/browsed as a collection,
/// not skimmed as recent activity. `spotter` is fetched either way (cheap
/// — same query, no extra round trip) even though only the Everyone view
/// actually displays it, so one model/query shape serves both scopes.
struct MyGameSpotEntry: Decodable, Sendable, Equatable, Identifiable {
    let id: UUID
    let pointsCounted: Int
    let createdAt: Date
    /// The underlying `car_spots.id` — distinct from `id` above (this row's
    /// own `game_spot_entries.id`). Needed to resolve the real
    /// `activities.id` for the tap-through detail sheet's comment thread,
    /// same reasoning as `ActiveGameView.spotActivity(for:)`'s doc comment.
    let spotID: UUID
    /// The spotter's user id — `spotter` below only carries their display
    /// name/username, not an id, but the detail sheet's avatar-tap-to-
    /// profile needs one.
    let userID: UUID
    let spot: SpotSummary
    /// `nil` when the spot never matched a catalog entry — still earns a
    /// flat point and is exempt from repeat-prevention (see
    /// `GameProgressService.qualifies`), shown as its own "Unrated" group
    /// rather than dropped.
    let carDefinition: CarDefinitionSummary?
    let spotter: SpotterSummary

    struct SpotSummary: Decodable, Sendable, Equatable {
        let make: String
        let model: String
        let imageURL: String?
        /// Spotter-authored caption — feeds the tap-through detail sheet's
        /// synthesized `Spot`, same purpose as `GameQualifyingSpot.note`.
        /// Not shown on this row itself.
        let note: String?

        enum CodingKeys: String, CodingKey {
            case make, model
            case imageURL = "image_url"
            case note
        }
    }

    struct CarDefinitionSummary: Decodable, Sendable, Equatable {
        let rarityTier: RarityTier
        let productionStartYear: Int?
        let topSpeedMph: Int?

        enum CodingKeys: String, CodingKey {
            case rarityTier = "rarity_tier"
            case productionStartYear = "production_start_year"
            case topSpeedMph = "top_speed_mph"
        }
    }

    struct SpotterSummary: Decodable, Sendable, Equatable {
        let displayName: String?
        let username: String?

        enum CodingKeys: String, CodingKey {
            case displayName = "display_name"
            case username
        }

        var label: String { displayName ?? username ?? "Someone" }
    }

    enum CodingKeys: String, CodingKey {
        case id
        case pointsCounted = "points_counted"
        case createdAt = "created_at"
        case spotID = "spot_id"
        case userID = "user_id"
        case spot
        case carDefinition = "car_definition"
        case spotter
    }

    var displayTitle: String { "\(spot.make) \(spot.model)" }
    var rarityTier: RarityTier? { carDefinition?.rarityTier }
}

/// A single scoring event from `game_spot_entries` — deliberately just
/// enough to build a cumulative points-over-time trajectory per
/// participant (the progress card's sparkline/expanded chart) and link a
/// step back to the spot that caused it: no make/model/image/profile
/// joins, unlike `GameQualifyingSpot`/`MyGameSpotEntry`. See
/// `GameService.fetchGamePointsHistory`.
struct GamePointsHistoryEntry: Codable, Sendable, Equatable, Identifiable {
    let id: UUID
    let userID: UUID
    let spotID: UUID
    let pointsCounted: Int
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case userID = "user_id"
        case spotID = "spot_id"
        case pointsCounted = "points_counted"
        case createdAt = "created_at"
    }
}

/// A lighter row than the full `Game`, for the Games page's "Past Games"
/// list — the winner's profile is joined in directly (via a PostgREST
/// embed on `winner_user_id`) so the list can show a "so-and-so won"
/// badge without an extra query per row. `winner` is `nil` both when
/// nobody won (`winnerUserID == nil`, e.g. a time-based game nobody
/// scored in) and, separately, if the profile join itself comes back
/// empty — either way, the row just omits the badge.
struct PastGame: Decodable, Identifiable, Sendable {
    let id: UUID
    let title: String
    let completedAt: Date?
    let winnerUserID: UUID?
    let winner: WinnerProfile?

    enum CodingKeys: String, CodingKey {
        case id, title, winner
        case completedAt  = "completed_at"
        case winnerUserID = "winner_user_id"
    }

    struct WinnerProfile: Decodable, Sendable {
        let displayName: String?
        let username: String?

        enum CodingKeys: String, CodingKey {
            case displayName = "display_name"
            case username
        }

        var label: String { displayName ?? username ?? "Someone" }
    }
}
