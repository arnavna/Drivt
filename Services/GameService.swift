import Foundation
import Supabase

/// Bundled data the Active Game screen needs in one shot.
struct GameDetails {
    let game: Game
    let leaderboard: [GameLeaderboardEntry]
    let participants: [GameParticipantProfile]
    let recentSpots: [GameQualifyingSpot]

    /// Recent qualifying spots re-sorted by points — "top spots," free of
    /// a separate query since it's the same data recent spots already are.
    var topSpots: [GameQualifyingSpot] {
        recentSpots.sorted { $0.pointsCounted > $1.pointsCounted }
    }
}

/// Thrown by `GameService` for expected, user-facing failure conditions
/// (as opposed to network/decode errors, which just propagate as-is).
enum GameServiceError: LocalizedError {
    case alreadyInActiveGame
    case groupAlreadyHasActiveGame

    var errorDescription: String? {
        switch self {
        case .alreadyInActiveGame:
            return "You're already in an active Spot Race game. Finish it or wait for it to end before starting another."
        case .groupAlreadyHasActiveGame:
            return "This group already has an active Spot Race game. Finish it or wait for it to end before starting another."
        }
    }
}

/// Creates and reads `games`/`game_participants` and their aggregate
/// views. Does not decide *whether* a spot qualifies for a game — that's
/// `GameProgressService`, called after a spot is successfully submitted.
struct GameService {

    private let notificationService = NotificationService()

    private func requireUserID() async throws -> UUID {
        try await supabase.auth.session.user.id
    }

    // MARK: - Create

    /// Creates a `spot_race` game, auto-joins the creator (at 0, from
    /// right now), and invites every member of `groupID`. Invitees start
    /// `invited`, not `joined` — see `joinGame`.
    ///
    /// Enforces one active game per user: this is also gated in the UI
    /// (the "Start a Game" entry point only renders when the user has no
    /// active game), but that alone can't stop a double-tap/race, so this
    /// re-checks right before inserting.
    @discardableResult
    func createSpotRaceGame(
        title: String,
        winCondition: GameWinCondition,
        repeatPolicy: GameRepeatPolicy = .perUser,
        durationDays: Int? = nil,
        targetRarityTier: RarityTier? = nil,
        groupID: UUID? = nil
    ) async throws -> Game {
        let userID = try await requireUserID()

        guard try await fetchActiveGamesForCurrentUser().isEmpty else {
            throw GameServiceError.alreadyInActiveGame
        }
        // The check above only covers the creator's own games -- without
        // this, a different member of the same group (with no active game
        // of their own) could start a second, entirely separate game for
        // a group that already has one running.
        if let groupID, try await groupHasActiveGame(groupID: groupID) {
            throw GameServiceError.groupAlreadyHasActiveGame
        }

        let endsAt: Date?
        if winCondition == .mostPointsByEndTime, let durationDays {
            endsAt = Calendar.current.date(byAdding: .day, value: durationDays, to: Date())
        } else {
            endsAt = nil
        }

        struct NewGame: Encodable {
            let creator_id: UUID
            let group_id: UUID?
            let title: String
            let game_type: String
            let win_condition: String
            let repeat_policy: String
            let ends_at: Date?
            let target_rarity_tier: String?
        }

        let payload = NewGame(
            creator_id: userID, group_id: groupID, title: title,
            game_type: GameType.spotRace.rawValue, win_condition: winCondition.rawValue,
            repeat_policy: repeatPolicy.rawValue,
            ends_at: endsAt,
            target_rarity_tier: targetRarityTier?.rawValue
        )

        let game: Game = try await supabase
            .from("games")
            .insert(payload)
            .select()
            .single()
            .execute()
            .value

        // Creator is in immediately, at 0, from this exact moment.
        try await addParticipant(gameID: game.id, userID: userID, invitedBy: userID, autoJoin: true)

        // Games are always played through a group now — every member of
        // `groupID` gets invited. `groupID` is non-nil here in practice
        // (the New Game screen requires picking a group before Create
        // enables), but this stays a no-op rather than a hard error if not.
        var inviteeIDs = Set<UUID>()
        if let groupID {
            let members = try? await GroupService().fetchGroupMembers(groupID: groupID)
            inviteeIDs.formUnion((members ?? []).map(\.userID))
        }
        inviteeIDs.remove(userID)

        for inviteeID in inviteeIDs {
            // Best-effort per invitee — one bad id shouldn't fail the whole game creation.
            try? await addParticipant(gameID: game.id, userID: inviteeID, invitedBy: userID, autoJoin: false)
        }

        return game
    }

    private func groupHasActiveGame(groupID: UUID) async throws -> Bool {
        struct GameRow: Decodable { let id: UUID }
        let rows: [GameRow] = try await supabase
            .from("games")
            .select("id")
            .eq("group_id", value: groupID)
            .eq("status", value: GameStatus.active.rawValue)
            .limit(1)
            .execute()
            .value
        return !rows.isEmpty
    }

    /// How long a repeat invite from the same inviter to the same invitee
    /// stays suppressed — see `recentlyInvited`.
    private static let inviteThrottleWindow: TimeInterval = 10 * 60

    private func addParticipant(gameID: UUID, userID: UUID, invitedBy: UUID, autoJoin: Bool) async throws {
        // Computed before the insert below, so this particular invite can't
        // count as its own "recent" invite.
        let shouldNotify = autoJoin ? false : await !recentlyInvited(inviterID: invitedBy, inviteeID: userID)

        struct NewParticipant: Encodable {
            let game_id: UUID
            let user_id: UUID
            let status: String
            let joined_at: Date?
            let invited_by: UUID
        }
        let payload = NewParticipant(
            game_id: gameID, user_id: userID,
            status: (autoJoin ? GameParticipantStatus.joined : GameParticipantStatus.invited).rawValue,
            joined_at: autoJoin ? Date() : nil,
            invited_by: invitedBy
        )
        try await supabase.from("game_participants").insert(payload).execute()

        if shouldNotify {
            try? await notificationService.notifyGameInvite(to: userID, gameID: gameID)
        }
    }

    /// True if `inviterID` already invited `inviteeID` to *any* game within
    /// `inviteThrottleWindow`. Unlike the like/comment dedup in
    /// `NotificationService` (keyed on one shared resource id), each game
    /// invite targets a different `game_id` — there's no single resource to
    /// key a notifications-table dedup on — so this throttles at the
    /// source instead: someone spinning up many games and inviting the same
    /// person to each of them only pages that person once per window. The
    /// `game_participants` row is still inserted either way (they need to
    /// be a real participant to play); only the notification is suppressed.
    /// Fails open (returns false) on a lookup error, same rationale as
    /// `NotificationService`'s dedup checks.
    private func recentlyInvited(inviterID: UUID, inviteeID: UUID) async -> Bool {
        let cutoff = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-Self.inviteThrottleWindow))
        struct ExistingRow: Decodable { let id: UUID }
        let rows: [ExistingRow] = (try? await supabase
            .from("game_participants")
            .select("id")
            .eq("invited_by", value: inviterID)
            .eq("user_id", value: inviteeID)
            .gte("created_at", value: cutoff)
            .limit(1)
            .execute()
            .value) ?? []
        return !rows.isEmpty
    }

    // MARK: - Invites

    /// Pending (`invited`, not yet joined/declined) games for the
    /// signed-in user, newest first — what the Games top-bar invite
    /// sheet shows. Accepting one is `joinGame`; declining is
    /// `declineInvite`.
    func fetchPendingInvites() async throws -> [GameInvite] {
        let userID = try await requireUserID()
        return try await supabase
            .from("game_participants")
            .select("""
                id, game_id, created_at,
                game:games(title, win_condition, ends_at, target_rarity_tier, group:groups(name)),
                inviter:profiles!invited_by(display_name, username)
            """)
            .eq("user_id", value: userID)
            .eq("status", value: GameParticipantStatus.invited.rawValue)
            .order("created_at", ascending: false)
            .execute()
            .value
    }

    /// Declines a pending invite — marks the participant row `declined`
    /// so it drops out of `fetchPendingInvites()`. Never deletes the row,
    /// same "leave a trail, don't erase" convention as `declineGroupInvite`.
    func declineInvite(gameID: UUID) async throws {
        let userID = try await requireUserID()
        struct StatusUpdate: Encodable { let status: String }
        try await supabase
            .from("game_participants")
            .update(StatusUpdate(status: GameParticipantStatus.declined.rawValue))
            .eq("game_id", value: gameID)
            .eq("user_id", value: userID)
            .execute()
    }

    // MARK: - Join

    /// Marks the signed-in user `joined` in a game they were invited to —
    /// also what "Accept" on a pending invite calls. `joinedAt` is set to
    /// *now*, never backdated to the game's `startsAt` — their spots only
    /// start counting from this moment.
    func joinGame(gameID: UUID) async throws {
        // Creating a game already re-checks this (see createSpotRaceGame);
        // accepting an invite was the other, unguarded way to end up
        // "active" in more than one game at once, since nothing here
        // stopped someone from accepting several pending invites in a row.
        guard try await fetchActiveGamesForCurrentUser().isEmpty else {
            throw GameServiceError.alreadyInActiveGame
        }
        let userID = try await requireUserID()
        struct JoinUpdate: Encodable {
            let status: String
            let joined_at: Date
        }
        struct UpdatedRow: Decodable {
            let invitedBy: UUID?
            enum CodingKeys: String, CodingKey { case invitedBy = "invited_by" }
        }
        let updated: [UpdatedRow] = try await supabase
            .from("game_participants")
            .update(JoinUpdate(status: GameParticipantStatus.joined.rawValue, joined_at: Date()))
            .eq("game_id", value: gameID)
            .eq("user_id", value: userID)
            .select("invited_by")
            .execute()
            .value

        if let inviterID = updated.first?.invitedBy {
            try? await notificationService.notifyGameInviteAccepted(to: inviterID, gameID: gameID)
        }
    }

    // MARK: - Delete / Leave

    /// Deletes a game outright — only the creator's RLS policy
    /// (`games: creator deletes`) allows this to succeed.
    /// `game_participants`/`game_spot_entries` cascade-delete off
    /// `games(id)`, and `activities.game_id` sets to null, so no
    /// follow-up cleanup is needed here.
    func deleteGame(gameID: UUID) async throws {
        try await supabase
            .from("games")
            .delete()
            .eq("id", value: gameID)
            .execute()
    }

    /// Removes the signed-in user's own `game_participants` row — used
    /// for "Leave Game." A delete, not a status update, since
    /// `game_participants.status` has no "left" value in its check
    /// constraint (only invited/accepted/declined/joined).
    func leaveGame(gameID: UUID) async throws {
        let userID = try await requireUserID()
        try await supabase
            .from("game_participants")
            .delete()
            .eq("game_id", value: gameID)
            .eq("user_id", value: userID)
            .execute()
    }

    // MARK: - Fetch

    /// Active games (any status *now*, after lazily completing any
    /// `most_points_by_end_time` game whose time has passed) the current
    /// user has actually *joined* — newest first. Deliberately excludes
    /// `invited`/`declined` participant rows: a pending invite shouldn't
    /// show up as "your game" until the user accepts it (see
    /// `fetchPendingInvites`/`joinGame`), and a declined one never should.
    func fetchActiveGamesForCurrentUser() async throws -> [Game] {
        let userID = try await requireUserID()

        struct ParticipantGameID: Decodable {
            let gameID: UUID
            enum CodingKeys: String, CodingKey { case gameID = "game_id" }
        }
        let participantRows: [ParticipantGameID] = try await supabase
            .from("game_participants")
            .select("game_id")
            .eq("user_id", value: userID)
            .eq("status", value: GameParticipantStatus.joined.rawValue)
            .execute()
            .value
        let gameIDs = participantRows.map(\.gameID)
        guard !gameIDs.isEmpty else { return [] }

        let games: [Game] = try await supabase
            .from("games")
            .select()
            .in("id", values: gameIDs)
            .eq("status", value: GameStatus.active.rawValue)
            .order("created_at", ascending: false)
            .execute()
            .value

        var stillActive: [Game] = []
        for game in games {
            let resolved = (try? await GameProgressService().completeIfTimeExpired(game)) ?? game
            if resolved.isActive { stillActive.append(resolved) }
        }
        return stillActive
    }

    /// Just the `games` row itself — used by `GameLeaderboardViewModel`,
    /// which needs `startsAt`/`endsAt` for the chart's time axis and the
    /// "Replay Game" replay's duration, but not the heavier
    /// participants/recent-spots bundle `fetchGameDetails` returns. Doesn't
    /// run `GameProgressService.completeIfTimeExpired` — this page is
    /// reached from `ActiveGameView`, which already resolved that moments
    /// earlier.
    func fetchGame(gameID: UUID) async throws -> Game {
        try await supabase
            .from("games")
            .select()
            .eq("id", value: gameID)
            .single()
            .execute()
            .value
    }

    func fetchGameDetails(gameID: UUID) async throws -> GameDetails {
        var game: Game = try await supabase
            .from("games")
            .select()
            .eq("id", value: gameID)
            .single()
            .execute()
            .value

        if let resolved = try? await GameProgressService().completeIfTimeExpired(game) {
            game = resolved
        }

        async let leaderboard = fetchGameLeaderboard(gameID: gameID)
        async let participants = fetchParticipants(gameID: gameID)
        async let recentSpots = fetchRecentQualifyingSpots(gameID: gameID)

        return try await GameDetails(
            game: game,
            leaderboard: leaderboard,
            participants: participants,
            recentSpots: recentSpots
        )
    }

    /// Every participant, ranked by total qualifying points — 0 for
    /// anyone who hasn't scored yet (see the `game_leaderboard` view).
    func fetchGameLeaderboard(gameID: UUID) async throws -> [GameLeaderboardEntry] {
        try await supabase
            .from("game_leaderboard")
            .select()
            .eq("game_id", value: gameID)
            .order("total_points", ascending: false)
            .execute()
            .value
    }

    func fetchParticipants(gameID: UUID) async throws -> [GameParticipantProfile] {
        // Excludes `declined` — a user who turned down the invite should
        // disappear from the game entirely on the inviter's side, not just
        // stop being able to act on it themselves. Every other read path
        // here (`fetchActiveGamesForCurrentUser`, `fetchPendingInvites`)
        // already scopes by status; this was the one that didn't.
        let participants: [GameParticipant] = try await supabase
            .from("game_participants")
            .select()
            .eq("game_id", value: gameID)
            .neq("status", value: GameParticipantStatus.declined.rawValue)
            .execute()
            .value
        let ids = participants.map(\.userID)
        guard !ids.isEmpty else { return [] }

        let profiles: [Profile] = try await supabase
            .from("profiles")
            .select()
            .in("id", values: ids)
            .execute()
            .value
        let profilesByID = Dictionary(uniqueKeysWithValues: profiles.map { ($0.id, $0) })

        return participants.compactMap { participant in
            guard let profile = profilesByID[participant.userID] else { return nil }
            return GameParticipantProfile(participant: participant, profile: profile)
        }
    }

    enum GameSpotsScope: Hashable {
        /// Only the signed-in user's own claimed cars.
        case mine
        /// Every participant's claimed cars — relevant either way, but
        /// specifically what a Challenge-mode game needs so players can
        /// see what's still available.
        case everyone
    }

    /// Claimed cars in `gameID`, for either scope — both fetched in full,
    /// unpaged. `.mine` filters at the database (the signed-in user's own
    /// claims in one game are never large). `.everyone` relies on RLS
    /// already permitting any participant to read the whole game's entries
    /// (see the `game_spot_entries: select own or shared game` policy) and
    /// used to be paged (`.range`), but that fought with `MySpotsView`'s
    /// own per-tier "show N, expand" client-side cap — two truncation
    /// mechanisms stepping on each other. A game's total claimed-car count
    /// is small/bounded regardless of scope, so fetching everything up
    /// front is cheap and the per-tier UI cap is the only truncation now.
    func fetchClaimedSpots(gameID: UUID, scope: GameSpotsScope) async throws -> [MyGameSpotEntry] {
        let baseQuery = supabase
            .from("game_spot_entries")
            .select("""
                id, points_counted, created_at, spot_id, user_id,
                spot:car_spots(make, model, image_url, note),
                car_definition:car_definitions(rarity_tier, production_start_year, top_speed_mph, country_of_origin),
                spotter:profiles(display_name, username)
            """)
            .eq("game_id", value: gameID)

        switch scope {
        case .mine:
            let userID = try await requireUserID()
            return try await baseQuery
                .eq("user_id", value: userID)
                .order("created_at", ascending: false)
                .execute()
                .value
        case .everyone:
            return try await baseQuery
                .order("created_at", ascending: false)
                .execute()
                .value
        }
    }

    /// Every scoring event in `gameID`, oldest first — feeds the progress
    /// card's sparkline/expanded chart (`GameSparklineSection`). No joins
    /// (no make/model/image/profile) — just `user_id`/`points_counted`/
    /// `created_at` per row, so a per-user cumulative sum reproduces
    /// `game_leaderboard.total_points` exactly (that view is an
    /// unconditional `sum(points_counted)`, no `qualifies_for_win_condition`
    /// filter). A few dozen rows at maybe 150 bytes each even for a long-
    /// running game — this is the cheapest query on this screen by far,
    /// nowhere near the egress cost of a single thumbnail image.
    func fetchGamePointsHistory(gameID: UUID) async throws -> [GamePointsHistoryEntry] {
        try await supabase
            .from("game_spot_entries")
            .select("id, user_id, spot_id, points_counted, created_at")
            .eq("game_id", value: gameID)
            .order("created_at", ascending: true)
            .execute()
            .value
    }

    func fetchRecentQualifyingSpots(gameID: UUID, limit: Int = 25) async throws -> [GameQualifyingSpot] {
        try await supabase
            .from("game_qualifying_spots")
            .select()
            .eq("game_id", value: gameID)
            .order("created_at", ascending: false)
            .limit(limit)
            .execute()
            .value
    }

    /// Completed games the current user actually joined (same `joined`-only
    /// filter as `fetchActiveGamesForCurrentUser`), newest-completed first.
    /// The winner's profile is embedded via `winner:profiles!winner_user_id`
    /// so the Past Games list can show a winner badge with no extra
    /// per-row query — `winner` decodes to `nil` when `winnerUserID` is
    /// `nil` (nobody scored before a timed game ended).
    func fetchCompletedGamesForCurrentUser() async throws -> [PastGame] {
        let userID = try await requireUserID()

        struct ParticipantGameID: Decodable {
            let gameID: UUID
            enum CodingKeys: String, CodingKey { case gameID = "game_id" }
        }
        let participantRows: [ParticipantGameID] = try await supabase
            .from("game_participants")
            .select("game_id")
            .eq("user_id", value: userID)
            .eq("status", value: GameParticipantStatus.joined.rawValue)
            .execute()
            .value
        let gameIDs = participantRows.map(\.gameID)
        guard !gameIDs.isEmpty else { return [] }

        return try await supabase
            .from("games")
            .select("id, title, completed_at, winner_user_id, winner:profiles!winner_user_id(display_name, username)")
            .in("id", values: gameIDs)
            .eq("status", value: GameStatus.completed.rawValue)
            .order("completed_at", ascending: false)
            .execute()
            .value
    }

    /// The most recent game's `created_at` per group, for the given group
    /// IDs — used to rank the New Game screen's "Who's Playing" list by
    /// actual recent use rather than group creation date. A group absent
    /// from the result has never had a game created against it; callers
    /// fall back to the group's own `createdAt` in that case.
    ///
    /// Relying on `games` RLS ("select creator or participant") to scope
    /// this is safe here specifically because `createSpotRaceGame` always
    /// invites every member of a game's `groupID` — so any member of a
    /// group is always at least an invited participant on every game ever
    /// created against it, regardless of whether they joined.
    func fetchMostRecentGameDates(forGroupIDs groupIDs: [UUID]) async throws -> [UUID: Date] {
        guard !groupIDs.isEmpty else { return [:] }

        struct Row: Decodable {
            let groupID: UUID
            let createdAt: Date
            enum CodingKeys: String, CodingKey {
                case groupID = "group_id"
                case createdAt = "created_at"
            }
        }
        let rows: [Row] = try await supabase
            .from("games")
            .select("group_id, created_at")
            .in("group_id", values: groupIDs)
            .order("created_at", ascending: false)
            .execute()
            .value

        var result: [UUID: Date] = [:]
        for row in rows where result[row.groupID] == nil {
            result[row.groupID] = row.createdAt
        }
        return result
    }
}
