import Foundation

#if DEBUG
/// Testable examples for `GameProgressService`'s pure qualification/
/// completion logic — the parts that don't need a live Supabase session.
///
/// There's no XCTest target in this project yet (see
/// `CarDefinitionMatchingAndScoringExamples.swift` for the established
/// pattern this follows), so these are plain assertion-style checks. Call
/// `runGameProgressSelfChecks()` from anywhere in a debug build and
/// inspect the returned failure descriptions (empty array = everything
/// passed).
enum GameProgressExamples {
    private static let now = Date()

    private static func makeSpot(
        countsForPoints: Bool? = true,
        awardedPoints: Int? = 50,
        carDefinitionID: UUID? = nil,
        spottedAt: Date = now
    ) -> Spot {
        Spot(
            id: UUID(), spotterID: UUID(), make: "Honda", model: "Civic", year: 2020,
            color: nil, trim: nil, imageURL: nil, latitude: nil, longitude: nil,
            locationLabel: nil, note: nil, spottedAt: spottedAt,
            verificationStatus: .verified, aiConfidence: 0.9,
            countsForPoints: countsForPoints, carDefinitionID: carDefinitionID,
            aiMake: "Honda", aiModel: "Civic", aiEstimatedYearStart: 2019, aiEstimatedYearEnd: 2021,
            aiBodyStyle: "sedan", aiImageQualityScore: 0.9,
            basePointsAwarded: awardedPoints, bonusPointsAwarded: 0, awardedPoints: awardedPoints,
            carDefinition: nil
        )
    }

    private static func makeDefinition(make: String, model: String, trim: String? = nil, rarityTier: RarityTier) -> CarDefinition {
        CarDefinition(
            id: UUID(), make: make, model: model, trim: trim, generationName: nil,
            yearStart: 1990, yearEnd: 2026, bodyStyle: "sedan", rarityTier: rarityTier,
            basePoints: 10, topSpeedMph: nil, productionStartYear: nil,
            tags: [], region: "US", isActive: true,
            assetKey: nil, fallbackAssetKey: nil, createdAt: now, updatedAt: now
        )
    }

    private static func makeGame(
        winCondition: GameWinCondition,
        repeatPolicy: GameRepeatPolicy = .perUser,
        targetPoints: Int? = nil,
        targetRarityTier: RarityTier? = nil
    ) -> Game {
        Game(
            id: UUID(), creatorID: UUID(), groupID: nil, title: "Spot Race",
            gameType: .spotRace, winCondition: winCondition, repeatPolicy: repeatPolicy,
            status: .active, visibility: .private,
            startsAt: now, endsAt: winCondition == .mostPointsByEndTime ? now.addingTimeInterval(86400) : nil,
            targetPoints: targetPoints, targetRarityTier: targetRarityTier,
            targetCarMake: nil, targetCarModel: nil,
            winnerUserID: nil, completedAt: nil, createdAt: now, updatedAt: now
        )
    }

    static func run() -> [String] {
        var failures: [String] = []
        func check(_ name: String, _ condition: @autoclosure () -> Bool) {
            if !condition() { failures.append("FAILED: \(name)") }
        }

        // --- Base eligibility ---

        let verifiedSpot = makeSpot(countsForPoints: true, awardedPoints: 50)
        check("a verified, point-counting spot is eligible for games", GameProgressService.isSpotEligibleForGames(verifiedSpot))

        let unverifiedSpot = makeSpot(countsForPoints: false, awardedPoints: 50)
        check("an unverified spot (counts_for_points=false) is not eligible", !GameProgressService.isSpotEligibleForGames(unverifiedSpot))

        let noPointsSpot = makeSpot(countsForPoints: true, awardedPoints: 0)
        check("a verified spot worth 0 points is not eligible", !GameProgressService.isSpotEligibleForGames(noPointsSpot))

        let manualSpot = makeSpot(countsForPoints: nil, awardedPoints: nil)
        check("a manual spot (nil counts_for_points/points) is not eligible", !GameProgressService.isSpotEligibleForGames(manualSpot))

        // --- Point race counts awarded_points; same spot counts toward multiple games ---

        let civicDefinition = makeDefinition(make: "Honda", model: "Civic", rarityTier: .common)
        let pointSpot = makeSpot(awardedPoints: 42, carDefinitionID: civicDefinition.id)
        let mostPointsGame = makeGame(winCondition: .mostPointsByEndTime)
        let commonRarityGame = makeGame(winCondition: .firstToSpecificRarity, targetRarityTier: .common)

        check(
            "a verified spot qualifies for a most-points-by-end-time game",
            GameProgressService.qualifies(spot: pointSpot, matchedDefinition: civicDefinition, for: mostPointsGame)
        )
        check(
            "the SAME spot also qualifies for a different active game (specific-rarity) it's also in",
            GameProgressService.qualifies(spot: pointSpot, matchedDefinition: civicDefinition, for: commonRarityGame)
        )
        // Points-based qualification never looks at the spot's own points
        // value (that's just what gets recorded, always spot.awardedPoints
        // — see `recordEntry`) — it only asks "did this pass verification."

        // --- Unverified spot never qualifies for anything, regardless of win condition ---

        check(
            "an unverified spot cannot even reach per-game qualification checks",
            !GameProgressService.isSpotEligibleForGames(unverifiedSpot)
        )

        // --- first-to-specific-rarity matches the rarity tier only, regardless of make/model ---

        let rareGame = makeGame(winCondition: .firstToSpecificRarity, targetRarityTier: .rare)
        let rareF150 = makeDefinition(make: "Ford", model: "F-150", rarityTier: .rare)
        let rareTacoma = makeDefinition(make: "Toyota", model: "Tacoma", rarityTier: .rare)
        let commonCivic = makeDefinition(make: "Honda", model: "Civic", rarityTier: .common)

        check(
            "a car at the target rarity qualifies for a specific-rarity game",
            GameProgressService.qualifies(spot: makeSpot(carDefinitionID: rareF150.id), matchedDefinition: rareF150, for: rareGame)
        )
        check(
            "a completely different make/model at the SAME target rarity also qualifies",
            GameProgressService.qualifies(spot: makeSpot(carDefinitionID: rareTacoma.id), matchedDefinition: rareTacoma, for: rareGame)
        )
        check(
            "a car at a different rarity does not qualify for a specific-rarity game",
            !GameProgressService.qualifies(spot: makeSpot(carDefinitionID: commonCivic.id), matchedDefinition: commonCivic, for: rareGame)
        )
        check(
            "no catalog match at all never qualifies for a specific-rarity game",
            !GameProgressService.qualifies(spot: makeSpot(), matchedDefinition: nil, for: rareGame)
        )

        // --- Repeat prevention: Standard mode (most-points-by-end-time only) ---

        let repeatCivic = makeDefinition(make: "Honda", model: "Civic", rarityTier: .common)
        let repeatCivicSpot = makeSpot(awardedPoints: 42, carDefinitionID: repeatCivic.id)

        check(
            "a car not yet claimed by this user still qualifies",
            GameProgressService.qualifies(
                spot: repeatCivicSpot, matchedDefinition: repeatCivic,
                claimedByMe: [], for: mostPointsGame
            )
        )
        check(
            "the same car already claimed by this user in this game no longer qualifies",
            !GameProgressService.qualifies(
                spot: repeatCivicSpot, matchedDefinition: repeatCivic,
                claimedByMe: [repeatCivic.id], for: mostPointsGame
            )
        )
        let otherClaimedCar = makeDefinition(make: "Ford", model: "F-150", rarityTier: .common)
        check(
            "having claimed a DIFFERENT car doesn't block this one",
            GameProgressService.qualifies(
                spot: repeatCivicSpot, matchedDefinition: repeatCivic,
                claimedByMe: [otherClaimedCar.id], for: mostPointsGame
            )
        )
        check(
            "a spot with no catalog match is exempt from the repeat check even with claims present",
            GameProgressService.qualifies(
                spot: makeSpot(awardedPoints: 1, carDefinitionID: nil), matchedDefinition: nil,
                claimedByMe: [repeatCivic.id, otherClaimedCar.id], for: mostPointsGame
            )
        )
        // Real bug this covers: matchedDefinition comes from a separate,
        // best-effort network fetch (see recordSpotAgainstActiveGames) —
        // when that fetch has a transient hiccup, matchedDefinition ends
        // up nil even though the spot's own car_definition_id was valid
        // the whole time. The repeat check must still use spot's own id,
        // not silently exempt (and double-count) a car that was in fact
        // already claimed.
        check(
            "a spot still repeat-checks correctly even when matchedDefinition itself is nil (fetch failure), as long as the spot's own carDefinitionID is set",
            !GameProgressService.qualifies(
                spot: repeatCivicSpot, matchedDefinition: nil,
                claimedByMe: [repeatCivic.id], for: mostPointsGame
            )
        )
        check(
            "the repeat check only applies to most-points-by-end-time, not specific-rarity",
            GameProgressService.qualifies(
                spot: makeSpot(carDefinitionID: rareF150.id), matchedDefinition: rareF150,
                claimedByMe: [rareF150.id], for: rareGame
            )
        )
        check(
            "Standard mode ignores a claim by someone else entirely — only claimedByMe matters",
            GameProgressService.qualifies(
                spot: repeatCivicSpot, matchedDefinition: repeatCivic,
                claimedByMe: [], claimedByAnyone: [repeatCivic.id], for: mostPointsGame
            )
        )

        // --- Repeat prevention: Challenge mode (global — anyone's claim blocks everyone) ---

        let challengeGame = makeGame(winCondition: .mostPointsByEndTime, repeatPolicy: .global)

        check(
            "Challenge mode: a car nobody's claimed yet still qualifies",
            GameProgressService.qualifies(
                spot: repeatCivicSpot, matchedDefinition: repeatCivic,
                claimedByAnyone: [], for: challengeGame
            )
        )
        check(
            "Challenge mode: a car already claimed by ANYONE (not just this user) no longer qualifies",
            !GameProgressService.qualifies(
                spot: repeatCivicSpot, matchedDefinition: repeatCivic,
                claimedByMe: [], claimedByAnyone: [repeatCivic.id], for: challengeGame
            )
        )
        check(
            "Challenge mode: this user's own earlier claim also blocks them, same as anyone else's",
            !GameProgressService.qualifies(
                spot: repeatCivicSpot, matchedDefinition: repeatCivic,
                claimedByMe: [repeatCivic.id], claimedByAnyone: [repeatCivic.id], for: challengeGame
            )
        )
        check(
            "Challenge mode ignores claimedByMe entirely — only claimedByAnyone matters",
            !GameProgressService.qualifies(
                spot: repeatCivicSpot, matchedDefinition: repeatCivic,
                claimedByMe: [], claimedByAnyone: [repeatCivic.id], for: challengeGame
            )
        )

        // --- Late-joining player starts at joined_at, not game starts_at ---

        let gameStartsAt = now.addingTimeInterval(-3600 * 24) // started a day ago
        let lateJoinedAt = now.addingTimeInterval(-3600)      // joined an hour ago
        let spotBeforeJoining = makeSpot(spottedAt: gameStartsAt.addingTimeInterval(3600)) // 23h ago — before they joined
        let spotAfterJoining = makeSpot(spottedAt: now)                                    // just now — after they joined

        check(
            "a spot made before a late joiner's joined_at is excluded, even though it's after the game started",
            !GameProgressService.isSpotWithinParticipation(spot: spotBeforeJoining, joinedAt: lateJoinedAt)
        )
        check(
            "a spot made after a late joiner's joined_at is included",
            GameProgressService.isSpotWithinParticipation(spot: spotAfterJoining, joinedAt: lateJoinedAt)
        )

        return failures
    }
}

/// Convenience entry point matching the naming callers will look for.
func runGameProgressSelfChecks() -> [String] {
    GameProgressExamples.run()
}
#endif
