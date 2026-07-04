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

/// Creates and reads `games`/`game_participants` and their aggregate
/// views. Does not decide *whether* a spot qualifies for a game — that's
/// `GameProgressService`, called after a spot is successfully submitted.
struct GameService {

    private func requireUserID() async throws -> UUID {
        try await supabase.auth.session.user.id
    }

    // MARK: - Create

    /// Creates a `spot_race` game, auto-joins the creator (at 0, from
    /// right now), and invites the given friends and/or every member of
    /// `groupID` (both may be combined). Invitees start `invited`, not
    /// `joined` — see `joinGame`.
    @discardableResult
    func createSpotRaceGame(
        title: String,
        winCondition: GameWinCondition,
        durationDays: Int? = nil,
        targetPoints: Int? = nil,
        targetRarityTier: RarityTier? = nil,
        targetCarMake: String? = nil,
        targetCarModel: String? = nil,
        groupID: UUID? = nil,
        invitedFriendIDs: [UUID] = []
    ) async throws -> Game {
        let userID = try await requireUserID()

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
            let ends_at: Date?
            let target_points: Int?
            let target_rarity_tier: String?
            let target_car_make: String?
            let target_car_model: String?
        }

        let payload = NewGame(
            creator_id: userID, group_id: groupID, title: title,
            game_type: GameType.spotRace.rawValue, win_condition: winCondition.rawValue,
            ends_at: endsAt, target_points: targetPoints,
            target_rarity_tier: targetRarityTier?.rawValue,
            target_car_make: targetCarMake, target_car_model: targetCarModel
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

        var inviteeIDs = Set(invitedFriendIDs)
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

    private func addParticipant(gameID: UUID, userID: UUID, invitedBy: UUID, autoJoin: Bool) async throws {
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
    }

    // MARK: - Join

    /// Marks the signed-in user `joined` in a game they were invited to.
    /// `joinedAt` is set to *now*, never backdated to the game's
    /// `startsAt` — their spots only start counting from this moment.
    func joinGame(gameID: UUID) async throws {
        let userID = try await requireUserID()
        struct JoinUpdate: Encodable {
            let status: String
            let joined_at: Date
        }
        try await supabase
            .from("game_participants")
            .update(JoinUpdate(status: GameParticipantStatus.joined.rawValue, joined_at: Date()))
            .eq("game_id", value: gameID)
            .eq("user_id", value: userID)
            .execute()
    }

    // MARK: - Fetch

    /// Active games (any status *now*, after lazily completing any
    /// `most_points_by_end_time` game whose time has passed) the current
    /// user participates in, newest first.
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
        let participants: [GameParticipant] = try await supabase
            .from("game_participants")
            .select()
            .eq("game_id", value: gameID)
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
}
