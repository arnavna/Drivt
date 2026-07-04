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
        // rarity/specific-car win conditions. `nil` here means the spot
        // can still qualify for the two points-based conditions, just
        // never for rarity/specific-car (there's nothing to compare).
        var matchedDefinition: CarDefinition?
        if let definitionID = spot.carDefinitionID {
            matchedDefinition = try? await carDefinitionService.fetchDefinition(id: definitionID)
        }

        let participantByGameID = Dictionary(uniqueKeysWithValues: myParticipations.map { ($0.gameID, $0) })

        for game in activeGames {
            guard let participant = participantByGameID[game.id], let joinedAt = participant.joinedAt else { continue }
            // Never retroactively count a spot made before this user joined.
            guard Self.isSpotWithinParticipation(spot: spot, joinedAt: joinedAt) else { continue }
            guard Self.qualifies(spot: spot, matchedDefinition: matchedDefinition, for: game) else { continue }

            do {
                try await recordEntry(game: game, spot: spot, userID: userID, points: awardedPoints)
            } catch {
                // Most likely the unique (game_id, spot_id) constraint —
                // this spot was already recorded against this game.
                // Either way, don't let one game's failure stop the rest.
                continue
            }

            try? await activityService.logGameProgress()
            try? await completeIfWon(game: game, byUserID: userID)
        }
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
    /// checked by the caller.
    static func qualifies(spot: Spot, matchedDefinition: CarDefinition?, for game: Game) -> Bool {
        switch game.winCondition {
        case .mostPointsByEndTime, .firstToPoints:
            // Any verified, point-counting spot contributes.
            return true
        case .firstToRarity:
            guard let targetTier = game.targetRarityTier, let spotTier = matchedDefinition?.rarityTier else {
                return false
            }
            return spotTier >= targetTier // "or higher" — Comparable, see RarityTier
        case .firstToSpecificCar:
            guard let targetMake = game.targetCarMake, let targetModel = game.targetCarModel,
                  let definition = matchedDefinition else {
                return false
            }
            return normalize(definition.make) == normalize(targetMake)
                && normalize(definition.model) == normalize(targetModel)
        }
    }

    private func recordEntry(game: Game, spot: Spot, userID: UUID, points: Int) async throws {
        struct NewEntry: Encodable {
            let game_id: UUID
            let spot_id: UUID
            let user_id: UUID
            let points_counted: Int
            let qualifies_for_win_condition: Bool
        }
        let payload = NewEntry(
            game_id: game.id, spot_id: spot.id, user_id: userID,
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
        case .firstToRarity, .firstToSpecificCar:
            // "First participant to submit a verified qualifying spot" —
            // reaching this point (an entry was just recorded) means it
            // just happened.
            try await complete(game: game, winnerUserID: userID)
        case .firstToPoints:
            guard let target = game.targetPoints else { return }
            let leaderboard = try await gameService.fetchGameLeaderboard(gameID: game.id)
            guard let entry = leaderboard.first(where: { $0.userID == userID }),
                  Self.hasMetPointsTarget(totalPoints: entry.totalPoints, target: target) else {
                return
            }
            try await complete(game: game, winnerUserID: userID)
        }
    }

    /// Whether a `first_to_points` game's target has been met — pulled out
    /// as its own pure function purely so it's directly testable.
    static func hasMetPointsTarget(totalPoints: Int, target: Int) -> Bool {
        totalPoints >= target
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
            try? await activityService.logGameWon()
        }

        return updated.first ?? game
    }

    private static func normalize(_ text: String) -> String {
        text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
