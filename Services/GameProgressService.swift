import Foundation
import Supabase

/// Determines whether a freshly-submitted spot counts toward the current
/// user's active games, records it, and completes any game whose win
/// condition the spot just satisfied. Called once, best-effort, right
/// after a spot is successfully created — see
/// `CameraSpottingViewModel.submit()`, which calls this with `try?` so a
/// failure here never blocks or fails the spot submission itself.
struct GameProgressService {
    private let gameService = GameService()
    private let carDefinitionService = CarDefinitionService()
    private let activityService = ActivityService()
    private let notificationService = NotificationService()

    private func requireUserID() async throws -> UUID {
        try await supabase.auth.session.user.id
    }

    /// The core entry point.
    ///
    /// Base eligibility (checked once, up front, regardless of which
    /// games exist): the spot must already be verified and point-
    /// counting — `spot.countsForPoints == true && spot.awardedPoints >
    /// 0`. Unverified/manual-only spots never reach any game logic at
    /// all, matching the "games only count spots that already passed
    /// verification/scoring" rule.
    func recordSpotAgainstActiveGames(spot: Spot) async throws {
        guard Self.isSpotEligibleForGames(spot), let awardedPoints = spot.awardedPoints, awardedPoints > 0 else {
            return
        }

        let userID = try await requireUserID()

        let myParticipations: [GameParticipant] = try await supabase
            .from("game_participants")
            .select()
            .eq("user_id", value: userID)
            .eq("status", value: GameParticipantStatus.joined.rawValue)
            .execute()
            .value
        guard !myParticipations.isEmpty else { return }

        let gameIDs = myParticipations.map(\.gameID)
        let activeGames: [Game] = try await supabase
            .from("games")
            .select()
            .in("id", values: gameIDs)
            .eq("status", value: GameStatus.active.rawValue)
            .execute()
            .value
        guard !activeGames.isEmpty else { return }

        // Resolve the spot's matched catalog entry once — needed for the
        // specific-rarity win condition. `nil` here means the spot can
        // still qualify for most-points-by-end-time, just never for
        // specific-rarity (there's no rarity to compare).
        var matchedDefinition: CarDefinition?
        if let definitionID = spot.carDefinitionID {
            matchedDefinition = try? await carDefinitionService.fetchDefinition(id: definitionID)
        }

        let participantByGameID = Dictionary(uniqueKeysWithValues: myParticipations.map { ($0.gameID, $0) })

        // This user's already-claimed cars per active game — fetched once
        // up front for the whole batch, not per-game, so `qualifies()`
        // below can stay a pure/synchronous function (see its own doc
        // comment on why that matters) rather than needing to become
        // async and lose its direct testability via `GameProgressExamples`.
        let claimedCarsByGameID = try await fetchAlreadyClaimedCarDefinitionIDs(userID: userID, gameIDs: gameIDs)

        for game in activeGames {
            guard let participant = participantByGameID[game.id], let joinedAt = participant.joinedAt else { continue }
            // Never retroactively count a spot made before this user joined.
            guard Self.isSpotWithinParticipation(spot: spot, joinedAt: joinedAt) else { continue }
            let alreadyClaimed = claimedCarsByGameID[game.id] ?? []
            guard Self.qualifies(spot: spot, matchedDefinition: matchedDefinition, alreadyClaimedCarDefinitionIDs: alreadyClaimed, for: game) else { continue }

            do {
                try await recordEntry(game: game, spot: spot, userID: userID, carDefinitionID: matchedDefinition?.id, points: awardedPoints)
            } catch {
                // Most likely the unique (game_id, spot_id) constraint —
                // this spot was already recorded against this game.
                // Either way, don't let one game's failure stop the rest.
                continue
            }

            try? await completeIfWon(game: game, byUserID: userID)
        }
    }

    /// Whether the signed-in user's current active most-points-by-end-time
    /// game (if any — a user can only ever have one active game at a time,
    /// see `GameService.createSpotRaceGame`) already has an entry for
    /// `carDefinitionID` recorded against them. Surfaced in the UI *before*
    /// submission (see `CameraSpottingViewModel.isAlreadyClaimedInActiveGame`)
    /// so the user knows ahead of time this won't earn game points — this
    /// mirrors, but doesn't replace, the authoritative repeat check
    /// `qualifies()` already does server-side inside
    /// `recordSpotAgainstActiveGames` at actual submit time. Best-effort:
    /// `false` on any failure or when there's no qualifying active game,
    /// never throws — this is advisory only, never a gate on posting.
    func isCarAlreadyClaimedInActiveGame(carDefinitionID: UUID) async -> Bool {
        guard let userID = try? await requireUserID() else { return false }
        guard let activeGames = try? await gameService.fetchActiveGamesForCurrentUser(),
              let game = activeGames.first(where: { $0.winCondition == .mostPointsByEndTime }) else {
            return false
        }

        struct ExistingRow: Decodable { let id: UUID }
        let rows: [ExistingRow] = (try? await supabase
            .from("game_spot_entries")
            .select("id")
            .eq("game_id", value: game.id)
            .eq("user_id", value: userID)
            .eq("car_definition_id", value: carDefinitionID)
            .limit(1)
            .execute()
            .value) ?? []
        return !rows.isEmpty
    }

    /// Whether a spot has passed anti-cheat verification/scoring at all —
    /// the one gate every game, regardless of win condition, always
    /// applies. Pure/static and `internal` (not `private`) so it's
    /// directly testable — see `GameProgressExamples`.
    static func isSpotEligibleForGames(_ spot: Spot) -> Bool {
        spot.countsForPoints == true && (spot.awardedPoints ?? 0) > 0
    }

    /// Whether `spot` was made at or after `joinedAt` — a late joiner
    /// never gets retroactive credit for spots made before they joined,
    /// even if the game itself started earlier.
    static func isSpotWithinParticipation(spot: Spot, joinedAt: Date) -> Bool {
        spot.spottedAt >= joinedAt
    }

    /// Whether `spot` satisfies `game`'s win-condition-specific rule. Base
    /// gates (verified/point-counting, joined-before-spot) are already
    /// checked by the caller. `alreadyClaimedCarDefinitionIDs` is this
    /// user's own claimed-car set *for this specific game* — the caller
    /// resolves it once per batch (a DB read) so this function itself
    /// stays pure/synchronous and directly testable, same as before.
    static func qualifies(
        spot: Spot, matchedDefinition: CarDefinition?,
        alreadyClaimedCarDefinitionIDs: Set<UUID> = [], for game: Game
    ) -> Bool {
        switch game.winCondition {
        case .mostPointsByEndTime:
            // Default repeat policy: a car (by catalog identity, not the
            // literal physical vehicle — see the fuzzy-match work this
            // depends on) this user has already scanned in this game
            // doesn't earn points again. A spot with no catalog match at
            // all has nothing to dedupe against, so it's exempt — always
            // qualifies, same as before.
            if let definitionID = matchedDefinition?.id, alreadyClaimedCarDefinitionIDs.contains(definitionID) {
                return false
            }
            return true
        case .firstToSpecificRarity:
            // No repeat check here: this win condition already completes
            // the game on the very first qualifying spot (see
            // `completeIfWon`), so there's never a second qualifying spot
            // in the same still-active game to repeat against.
            guard let targetRarityTier = game.targetRarityTier, let definition = matchedDefinition else {
                return false
            }
            return definition.rarityTier == targetRarityTier
        }
    }

    /// This user's claimed `car_definition_id`s, grouped by game, across
    /// `gameIDs` — one batched query rather than one per game. A `nil`
    /// `car_definition_id` (a no-catalog-match spot recorded before this
    /// column existed, or before a future definition was deactivated) is
    /// dropped rather than tracked, matching `qualifies()`'s own "nothing
    /// to dedupe against" exemption.
    private func fetchAlreadyClaimedCarDefinitionIDs(userID: UUID, gameIDs: [UUID]) async throws -> [UUID: Set<UUID>] {
        guard !gameIDs.isEmpty else { return [:] }

        struct ClaimedRow: Decodable {
            let gameID: UUID
            let carDefinitionID: UUID?
            enum CodingKeys: String, CodingKey {
                case gameID = "game_id"
                case carDefinitionID = "car_definition_id"
            }
        }
        let rows: [ClaimedRow] = try await supabase
            .from("game_spot_entries")
            .select("game_id, car_definition_id")
            .eq("user_id", value: userID)
            .in("game_id", values: gameIDs)
            .execute()
            .value

        var result: [UUID: Set<UUID>] = [:]
        for row in rows {
            guard let definitionID = row.carDefinitionID else { continue }
            result[row.gameID, default: []].insert(definitionID)
        }
        return result
    }

    private func recordEntry(game: Game, spot: Spot, userID: UUID, carDefinitionID: UUID?, points: Int) async throws {
        struct NewEntry: Encodable {
            let game_id: UUID
            let spot_id: UUID
            let user_id: UUID
            let car_definition_id: UUID?
            let points_counted: Int
            let qualifies_for_win_condition: Bool
        }
        let payload = NewEntry(
            game_id: game.id, spot_id: spot.id, user_id: userID,
            car_definition_id: carDefinitionID,
            points_counted: points, qualifies_for_win_condition: true
        )
        try await supabase.from("game_spot_entries").insert(payload).execute()
    }

    /// Checks whether `game`'s win condition is now met by `userID` and,
    /// if so, completes it.
    private func completeIfWon(game: Game, byUserID userID: UUID) async throws {
        switch game.winCondition {
        case .mostPointsByEndTime:
            return // time-based only — see completeIfTimeExpired
        case .firstToSpecificRarity:
            // "First participant to submit a verified qualifying spot" —
            // reaching this point (an entry was just recorded) means it
            // just happened.
            try await complete(game: game, winnerUserID: userID)
        }
    }

    /// Lazily completes a `most_points_by_end_time` game once its end
    /// time has passed. There's no scheduled server-side job in this app
    /// yet, so this runs opportunistically whenever the game is next read
    /// (list/detail fetch) — see TODO below for a real fix.
    ///
    /// TODO: replace this with a proper scheduled job (e.g. Supabase cron
    /// + an edge function) that completes expired games on a timer,
    /// independent of anyone opening the app. Until then, a
    /// `most_points_by_end_time` game whose time passes while nobody
    /// reads it just sits `active` a little longer than it should.
    func completeIfTimeExpired(_ game: Game) async throws -> Game {
        guard game.isActive, game.winCondition == .mostPointsByEndTime,
              let endsAt = game.endsAt, endsAt <= Date() else {
            return game
        }

        let leaderboard = try await gameService.fetchGameLeaderboard(gameID: game.id)
        guard let topEntry = leaderboard.max(by: { $0.totalPoints < $1.totalPoints }), topEntry.totalPoints > 0 else {
            return try await complete(game: game, winnerUserID: nil)
        }
        return try await complete(game: game, winnerUserID: topEntry.userID)
    }

    /// Conditional completion — the update only applies if the game is
    /// still `active` at the moment it runs, so if two participants
    /// somehow qualify at nearly the same instant, only the first
    /// completing UPDATE actually takes effect; the second matches zero
    /// rows (status already `completed`) and silently no-ops. Returns the
    /// row as the database now has it (either freshly completed, or
    /// whatever another racing update already left it as).
    @discardableResult
    private func complete(game: Game, winnerUserID: UUID?) async throws -> Game {
        struct CompleteUpdate: Encodable {
            let status: String
            let winner_user_id: UUID?
            let completed_at: Date
        }
        let updated: [Game] = try await supabase
            .from("games")
            .update(CompleteUpdate(
                status: GameStatus.completed.rawValue,
                winner_user_id: winnerUserID,
                completed_at: Date()
            ))
            .eq("id", value: game.id)
            .eq("status", value: GameStatus.active.rawValue)
            .select()
            .execute()
            .value

        // Only log "game won" from the actual winner's own client/session
        // — this function can also complete a game while a *different*
        // participant is merely viewing it (lazy time-based completion),
        // and activities always attribute to the current session's user.
        if let winnerUserID, !updated.isEmpty, let myID = try? await requireUserID(), myID == winnerUserID {
            try? await activityService.logGameWon(gameID: game.id)
        }

        // Notifying the losers doesn't depend on whose session completed
        // the game (unlike the activity log above) — fires regardless of
        // who triggered this lazy completion, since the recipients aren't
        // the current user either way.
        if let winnerUserID, !updated.isEmpty {
            let participants = (try? await gameService.fetchParticipants(gameID: game.id)) ?? []
            let others = participants.filter { $0.participant.userID != winnerUserID }
            try? await notificationService.notifyParticipantsOfGameWin(
                gameID: game.id, winnerID: winnerUserID,
                otherParticipantIDs: others.map(\.participant.userID),
                otherParticipantNames: others.map(\.displayLabel)
            )
        }

        return updated.first ?? game
    }
}
