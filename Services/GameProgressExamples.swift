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
            basePointsAwarded: awardedPoints, bonusPointsAwarded: 0, awardedPoints: awardedPoints
        )
    }

    private static func makeDefinition(make: String, model: String, trim: String? = nil, rarityTier: RarityTier) -> CarDefinition {
        CarDefinition(
            id: UUID(), make: make, model: model, trim: trim, generationName: nil,
            yearStart: 1990, yearEnd: 2026, bodyStyle: "sedan", rarityTier: rarityTier,
            basePoints: 10, tags: [], region: "US", isActive: true,
            assetKey: nil, fallbackAssetKey: nil, createdAt: now, updatedAt: now
        )
    }

    private static func makeGame(
        winCondition: GameWinCondition,
        targetPoints: Int? = nil,
        targetRarityTier: RarityTier? = nil,
        targetCarMake: String? = nil,
        targetCarModel: String? = nil
    ) -> Game {
        Game(
            id: UUID(), creatorID: UUID(), groupID: nil, title: "Spot Race",
            gameType: .spotRace, winCondition: winCondition, status: .active, visibility: .private,
            startsAt: now, endsAt: winCondition == .mostPointsByEndTime ? now.addingTimeInterval(86400) : nil,
            targetPoints: targetPoints, targetRarityTier: targetRarityTier,
            targetCarMake: targetCarMake, targetCarModel: targetCarModel,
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

        let civicDefinition = makeDefinition(make: "Honda", model: "Civic", rarityTier: .daily)
        let pointSpot = makeSpot(awardedPoints: 42, carDefinitionID: civicDefinition.id)
        let mostPointsGame = makeGame(winCondition: .mostPointsByEndTime)
        let firstToPointsGame = makeGame(winCondition: .firstToPoints, targetPoints: 100)

        check(
            "a verified spot qualifies for a most-points-by-end-time game",
            GameProgressService.qualifies(spot: pointSpot, matchedDefinition: civicDefinition, for: mostPointsGame)
        )
        check(
            "the SAME spot also qualifies for a first-to-points game it's also in",
            GameProgressService.qualifies(spot: pointSpot, matchedDefinition: civicDefinition, for: firstToPointsGame)
        )
        // Points-based qualification never looks at the spot's own points
        // value (that's just what gets recorded, always spot.awardedPoints
        // — see `recordEntry`) — it only asks "did this pass verification."

        // --- Unverified spot never qualifies for anything, regardless of win condition ---

        check(
            "an unverified spot cannot even reach per-game qualification checks",
            !GameProgressService.isSpotEligibleForGames(unverifiedSpot)
        )

        // --- first-to-points completes when target is reached ---

        check("100 points does not meet a 250-point target", !GameProgressService.hasMetPointsTarget(totalPoints: 100, target: 250))
        check("250 points meets a 250-point target", GameProgressService.hasMetPointsTarget(totalPoints: 250, target: 250))
        check("300 points exceeds and meets a 250-point target", GameProgressService.hasMetPointsTarget(totalPoints: 300, target: 250))

        // --- first-to-rarity respects rarity order ("or higher") ---

        let unicornCar = makeDefinition(make: "Bugatti", model: "Chiron", rarityTier: .unicorn)
        let rareCar = makeDefinition(make: "Porsche", model: "911", rarityTier: .rare)
        let legendaryOrHigherGame = makeGame(winCondition: .firstToRarity, targetRarityTier: .legendary)

        check(
            "a unicorn-tier spot qualifies for a 'legendary or higher' game",
            GameProgressService.qualifies(
                spot: makeSpot(carDefinitionID: unicornCar.id), matchedDefinition: unicornCar, for: legendaryOrHigherGame
            )
        )
        check(
            "a rare-tier spot does NOT qualify for a 'legendary or higher' game",
            !GameProgressService.qualifies(
                spot: makeSpot(carDefinitionID: rareCar.id), matchedDefinition: rareCar, for: legendaryOrHigherGame
            )
        )
        check(
            "a spot with no matched car definition cannot qualify for a rarity game",
            !GameProgressService.qualifies(spot: makeSpot(carDefinitionID: nil), matchedDefinition: nil, for: legendaryOrHigherGame)
        )

        // --- first-to-specific-car matches make/model only, not trim ---

        let f150Game = makeGame(winCondition: .firstToSpecificCar, targetCarMake: "Ford", targetCarModel: "F-150")
        let f150 = makeDefinition(make: "Ford", model: "F-150", rarityTier: .daily)
        let f150WithTrim = makeDefinition(make: "Ford", model: "F-150", trim: "Raptor", rarityTier: .daily)
        let unrelatedCar = makeDefinition(make: "Toyota", model: "Tacoma", rarityTier: .daily)

        check(
            "an exact make+model match qualifies for a specific-car game",
            GameProgressService.qualifies(spot: makeSpot(carDefinitionID: f150.id), matchedDefinition: f150, for: f150Game)
        )
        check(
            "make+model still matches even when the definition has a trim (trim is ignored)",
            GameProgressService.qualifies(spot: makeSpot(carDefinitionID: f150WithTrim.id), matchedDefinition: f150WithTrim, for: f150Game)
        )
        check(
            "a different make/model does not qualify for a specific-car game",
            !GameProgressService.qualifies(spot: makeSpot(carDefinitionID: unrelatedCar.id), matchedDefinition: unrelatedCar, for: f150Game)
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
