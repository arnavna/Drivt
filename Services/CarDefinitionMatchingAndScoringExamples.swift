import Foundation

#if DEBUG
/// Testable examples for `CarDefinitionService.bestMatch` and
/// `SpotScoringService.calculateSpotPoints`.
///
/// There's no XCTest target in this project yet, so these are plain
/// assertion-style checks rather than `XCTestCase`s — call
/// `runCarDefinitionMatchingAndScoringSelfChecks()` from anywhere in a
/// debug build (e.g. temporarily from `StealthStartupApp.init()`, or a
/// debug-menu button) and inspect the returned failure descriptions
/// (empty array = everything passed). If a real test target gets added
/// later, each `check` below maps almost directly onto an `XCTAssert*`.
enum CarDefinitionMatchingExamples {
    static func makeFixtureCandidates() -> [CarDefinition] {
        let now = Date()
        func definition(
            make: String, model: String, trim: String? = nil,
            yearStart: Int, yearEnd: Int, bodyStyle: String?,
            rarityTier: RarityTier, basePoints: Int
        ) -> CarDefinition {
            CarDefinition(
                id: UUID(), make: make, model: model, trim: trim, generationName: nil,
                yearStart: yearStart, yearEnd: yearEnd, bodyStyle: bodyStyle,
                rarityTier: rarityTier, basePoints: basePoints,
                topSpeedMph: nil, productionStartYear: nil, tags: [], region: "US",
                isActive: true, assetKey: nil, fallbackAssetKey: nil,
                createdAt: now, updatedAt: now
            )
        }

        return [
            definition(make: "Honda", model: "Civic", yearStart: 1996, yearEnd: 2026, bodyStyle: "sedan", rarityTier: .common, basePoints: 10),
            definition(make: "Honda", model: "Civic", trim: "Type R", yearStart: 2017, yearEnd: 2026, bodyStyle: "hatchback", rarityTier: .enthusiast, basePoints: 75),
            definition(make: "BMW", model: "M3", yearStart: 1990, yearEnd: 2000, bodyStyle: "coupe", rarityTier: .enthusiast, basePoints: 75),
            definition(make: "BMW", model: "M3", yearStart: 2001, yearEnd: 2026, bodyStyle: "coupe", rarityTier: .enthusiast, basePoints: 75),
            definition(make: "BMW", model: "3 Series", yearStart: 1990, yearEnd: 2026, bodyStyle: "sedan", rarityTier: .uncommon, basePoints: 25),
            // A "3 Series" row with an M3 trim — exists only so the self-check
            // below can prove a user-typed (not AI-confirmed) trim never
            // matches into it.
            definition(make: "BMW", model: "3 Series", trim: "M3", yearStart: 1990, yearEnd: 2026, bodyStyle: "sedan", rarityTier: .enthusiast, basePoints: 75),
            // Fuzzy-match fixtures: catalog has no "CR-V Hybrid" row at
            // all, and splits Corvette into a base row plus a separate,
            // rarer "Corvette Stingray" row.
            definition(make: "Honda", model: "CR-V", yearStart: 1996, yearEnd: 2026, bodyStyle: "SUV", rarityTier: .common, basePoints: 10),
            definition(make: "Chevrolet", model: "Corvette", yearStart: 1953, yearEnd: 2026, bodyStyle: "coupe", rarityTier: .enthusiast, basePoints: 50),
            definition(make: "Chevrolet", model: "Corvette Stingray", yearStart: 2020, yearEnd: 2026, bodyStyle: "coupe", rarityTier: .rare, basePoints: 100),
            // Diacritic fixture: catalog stores the plain-ASCII spelling —
            // the real-world case that motivated the diacritic-insensitive
            // normalize() fix was the AI returning the accented "Huracán"
            // against exactly this row.
            definition(make: "Lamborghini", model: "Huracan", yearStart: 2014, yearEnd: 2026, bodyStyle: "coupe", rarityTier: .rare, basePoints: 200),
            definition(make: "Generic", model: "Sedan", yearStart: 1990, yearEnd: 2026, bodyStyle: "sedan", rarityTier: .common, basePoints: 10),
            definition(make: "Generic", model: "Coupe", yearStart: 1990, yearEnd: 2026, bodyStyle: "coupe", rarityTier: .common, basePoints: 10),
        ]
    }

    static func run() -> [String] {
        var failures: [String] = []
        func check(_ name: String, _ condition: @autoclosure () -> Bool) {
            if !condition() { failures.append("FAILED: \(name)") }
        }

        let candidates = makeFixtureCandidates()

        // Exact make + model + year + trim.
        let typeR = CarDefinitionService.bestMatch(
            among: candidates, make: "Honda", model: "Civic", trim: "Type R",
            estimatedYearStart: 2019, estimatedYearEnd: 2021, bodyStyle: "hatchback"
        )
        check("exact make+model+year+trim matches Civic Type R", typeR?.definition.trim == "Type R")
        check("exact match quality is .exactWithTrim", typeR?.quality == .exactWithTrim)

        // make + model + year, no trim given -> should NOT match the
        // Type R row just because make/model match; year range picks the
        // base Civic since Type R only starts 2017.
        let civicNoTrim = CarDefinitionService.bestMatch(
            among: candidates, make: "Honda", model: "Civic", trim: nil,
            estimatedYearStart: 2005, estimatedYearEnd: 2008, bodyStyle: "sedan"
        )
        check("make+model+year (no trim) matches base Civic, not Type R", civicNoTrim?.definition.trim == nil)
        check("make+model+year quality is .makeModelYear", civicNoTrim?.quality == .makeModelYear)

        // make + model only — year estimate outside every candidate's
        // range, should still match on make+model alone.
        let m3OutOfRange = CarDefinitionService.bestMatch(
            among: candidates, make: "BMW", model: "M3", trim: nil,
            estimatedYearStart: 1970, estimatedYearEnd: 1975, bodyStyle: "coupe"
        )
        check("make+model with no year overlap still matches on make+model", m3OutOfRange?.definition.make == "BMW")
        check("make+model (no year overlap) quality is .makeModel", m3OutOfRange?.quality == .makeModel)

        // No make/model match at all -> falls back to the generic
        // body-style anchor, never a specific unrelated real car.
        let unknownSedan = CarDefinitionService.bestMatch(
            among: candidates, make: "Totally Fake Motors", model: "Nonexistent", trim: nil,
            estimatedYearStart: 2020, estimatedYearEnd: 2022, bodyStyle: "sedan"
        )
        check("unknown make/model falls back to generic sedan", unknownSedan?.definition.make == "Generic")
        check("generic fallback quality is .bodyStyleOnly", unknownSedan?.quality == .bodyStyleOnly)
        check("generic fallback is always .common tier", unknownSedan?.definition.rarityTier == .common)

        // No make/model match AND no body style -> no match at all.
        let noMatch = CarDefinitionService.bestMatch(
            among: candidates, make: "Totally Fake Motors", model: "Nonexistent", trim: nil,
            estimatedYearStart: nil, estimatedYearEnd: nil, bodyStyle: nil
        )
        check("no make/model match and no body style yields nil", noMatch == nil)

        // --- Fuzzy fallback ---

        // No "CR-V Hybrid" row exists at all — should fuzzy-resolve to
        // the plain "CR-V" row rather than falling all the way to a
        // generic/nil match.
        let crvHybrid = CarDefinitionService.bestMatch(
            among: candidates, make: "Honda", model: "CR-V Hybrid", trim: nil,
            estimatedYearStart: 2022, estimatedYearEnd: 2022, bodyStyle: "SUV"
        )
        check("CR-V Hybrid fuzzy-matches the CR-V row", crvHybrid?.definition.model == "CR-V")
        check("CR-V Hybrid fuzzy match quality is .fuzzyModel", crvHybrid?.quality == .fuzzyModel)

        // A guess containing words from *both* the base Corvette and the
        // more specific Corvette Stingray rows should resolve to the more
        // specific one — the closest match still fully justified by what
        // the guess actually said.
        let corvetteStingrayVariant = CarDefinitionService.bestMatch(
            among: candidates, make: "Chevrolet", model: "Corvette Stingray Convertible", trim: nil,
            estimatedYearStart: 2021, estimatedYearEnd: 2021, bodyStyle: "coupe"
        )
        check(
            "guess containing extra words resolves to the more specific Stingray row, not base Corvette",
            corvetteStingrayVariant?.definition.model == "Corvette Stingray"
        )

        // Never guess upward: a guess containing "Corvette" but not
        // "Stingray" must resolve to the plainer base Corvette row, never
        // the more specific/rarer Stingray row it never actually named —
        // even though "Corvette Sport" and "Corvette Stingray" share a word.
        let vagueCorvetteGuess = CarDefinitionService.bestMatch(
            among: candidates, make: "Chevrolet", model: "Corvette Sport", trim: nil,
            estimatedYearStart: 2021, estimatedYearEnd: 2021, bodyStyle: "coupe"
        )
        check(
            "a guess naming only the base model resolves to it, never the rarer Stingray row",
            vagueCorvetteGuess?.definition.model == "Corvette"
        )
        check(
            "that fuzzy match does not receive Stingray-level rarity/points",
            vagueCorvetteGuess?.definition.rarityTier == .enthusiast && vagueCorvetteGuess?.definition.basePoints == 50
        )

        // --- Diacritic-insensitive matching ---

        // The real-world bug this covers: the AI returned the accented
        // "Huracán," the catalog stores plain-ASCII "Huracan," and an
        // exact-string compare silently fell through to the generic
        // body-style fallback — a rare-tier Lamborghini scored like an
        // unidentified common car. Must match directly (not via the fuzzy
        // fallback, which wouldn't help here — token sets {"huracán"} and
        // {"huracan"} aren't subsets of each other without folding).
        let accentedGuess = CarDefinitionService.bestMatch(
            among: candidates, make: "Lamborghini", model: "Huracán", trim: nil,
            estimatedYearStart: 2020, estimatedYearEnd: 2020, bodyStyle: "coupe"
        )
        check("accented AI guess matches the plain-ASCII catalog row directly", accentedGuess?.definition.model == "Huracan")
        check("accented match quality is .makeModelYear, not a fallback", accentedGuess?.quality == .makeModelYear)
        check("accented match gets the real rare tier, not generic common", accentedGuess?.definition.rarityTier == .rare)

        // And the reverse direction — a plain-ASCII guess against a
        // hypothetically-accented catalog entry — works the same way,
        // since folding is applied to both sides equally.
        let plainGuessAccentedCandidate = CarDefinitionService.bestMatch(
            among: [
                CarDefinition(
                    id: UUID(), make: "Citroën", model: "DS", trim: nil, generationName: nil,
                    yearStart: 1955, yearEnd: 1975, bodyStyle: "sedan",
                    rarityTier: .veryRare, basePoints: 150,
                    topSpeedMph: nil, productionStartYear: nil, tags: [], region: "EU",
                    isActive: true, assetKey: nil, fallbackAssetKey: nil,
                    createdAt: Date(), updatedAt: Date()
                )
            ],
            make: "Citroen", model: "DS", trim: nil,
            estimatedYearStart: 1960, estimatedYearEnd: 1960, bodyStyle: "sedan"
        )
        check(
            "plain-ASCII guess matches an accented catalog make",
            plainGuessAccentedCandidate?.definition.rarityTier == .veryRare
        )

        // --- Scoring ---

        // First-time, high-confidence exact model, perfect photo:
        // 10 base * (1 + 0.50 + 0.20 + 0.25) = 19.5 -> rounds to 20; bonus = 9.5 -> 10.
        let firstTimePerfect = SpotScoringService.calculateSpotPoints(
            basePoints: 10, isFirstTime: true, isHighConfidenceExactModel: true, imageQualityScore: 1.0
        )
        check("first-time perfect-photo total rounds to 20", firstTimePerfect.totalPoints == 20)
        check("first-time perfect-photo bonus rounds to 10", firstTimePerfect.bonusPoints == 10)
        check("base points always preserved as-is", firstTimePerfect.basePoints == 10)

        // Duplicate spot (not first-time), low-confidence/no exact model
        // match, no photo quality signal: no bonuses at all, points ==
        // base exactly.
        let duplicateNoBonus = SpotScoringService.calculateSpotPoints(
            basePoints: 75, isFirstTime: false, isHighConfidenceExactModel: false, imageQualityScore: nil
        )
        check("duplicate spot with no bonuses awards exactly base points", duplicateNoBonus.totalPoints == 75)
        check("duplicate spot with no bonuses has zero bonus points", duplicateNoBonus.bonusPoints == 0)

        // Partial photo quality is a partial bonus, not all-or-nothing:
        // 10 * (0.25 * 0.4) = 1.0 bonus.
        let partialPhotoQuality = SpotScoringService.calculateSpotPoints(
            basePoints: 10, isFirstTime: false, isHighConfidenceExactModel: false, imageQualityScore: 0.4
        )
        check("partial photo quality gives a partial (not zero, not max) bonus", partialPhotoQuality.bonusPoints == 1)

        // Out-of-range image quality scores are clamped, not rejected.
        let clampedQuality = SpotScoringService.calculateSpotPoints(
            basePoints: 100, isFirstTime: false, isHighConfidenceExactModel: false, imageQualityScore: 5.0
        )
        check("image quality above 1.0 is clamped to the max bonus", clampedQuality.bonusPoints == 25)

        // --- Acceptance scenarios from the submit-flow wiring task ---

        // A 2008 Honda Civic sedan resolves to the base Civic (not Type R,
        // which didn't exist until 2017) and scores common-tier points.
        let civic2008 = CarDefinitionService.bestMatch(
            among: candidates, make: "Honda", model: "Civic", trim: nil,
            estimatedYearStart: 2008, estimatedYearEnd: 2008, bodyStyle: "sedan"
        )
        check("2008 Honda Civic resolves to the base Civic", civic2008?.definition.trim == nil)
        check("2008 Honda Civic is common tier", civic2008?.definition.rarityTier == .common)
        let civic2008Points = SpotScoringService.calculateSpotPoints(
            basePoints: civic2008?.definition.basePoints ?? -1,
            isFirstTime: true, isHighConfidenceExactModel: false, imageQualityScore: nil
        )
        check("2008 Honda Civic scores common (10) base points", civic2008Points.basePoints == 10)

        // A duplicate Civic spot (same car_definition, not the user's
        // first) still earns points, just without the first-time bonus.
        let duplicateCivic = SpotScoringService.calculateSpotPoints(
            basePoints: civic2008?.definition.basePoints ?? -1,
            isFirstTime: false, isHighConfidenceExactModel: false, imageQualityScore: nil
        )
        check("duplicate Civic still earns points", duplicateCivic.totalPoints > 0)
        check("duplicate Civic earns no first-time bonus", duplicateCivic.bonusPoints == 0)
        check("duplicate Civic earns fewer points than a first-time spot would", duplicateCivic.totalPoints < civic2008Points.totalPoints)

        // The anti-cheat case this whole feature is about: AI confirms
        // "BMW 3 Series" with no trim. At submit time we must match using
        // the AI's own trim (nil here), never whatever the user typed —
        // so a user-typed "M3" never resolves to the M3-trim catalog row.
        let threeSeriesAIVerified = CarDefinitionService.bestMatch(
            among: candidates, make: "BMW", model: "3 Series", trim: nil, // AI's trim, not the user's
            estimatedYearStart: 2015, estimatedYearEnd: 2019, bodyStyle: "sedan"
        )
        check("BMW 3 Series (AI's trim: none) does not resolve to the M3 trim row", threeSeriesAIVerified?.definition.trim == nil)
        check("BMW 3 Series (AI's trim: none) is uncommon, not enthusiast", threeSeriesAIVerified?.definition.rarityTier == .uncommon)
        check(
            "BMW 3 Series does not receive M3-level (75) points",
            (threeSeriesAIVerified?.definition.basePoints ?? -1) != 75
        )

        // Rarity tiers require progressively higher confidence — a
        // confidence that would pass for a common car must not pass for a
        // high-rarity one.
        check("common requires the lowest confidence", RarityTier.common.requiredConfidence == 0.60)
        check("ultra_rare requires the highest confidence", RarityTier.ultraRare.requiredConfidence == 0.90)
        check(
            "rarity confidence bars strictly increase with rarity",
            RarityTier.common.requiredConfidence < RarityTier.uncommon.requiredConfidence
                && RarityTier.uncommon.requiredConfidence < RarityTier.enthusiast.requiredConfidence
                && RarityTier.enthusiast.requiredConfidence < RarityTier.rare.requiredConfidence
                && RarityTier.rare.requiredConfidence < RarityTier.veryRare.requiredConfidence
                && RarityTier.veryRare.requiredConfidence < RarityTier.ultraRare.requiredConfidence
        )
        let midConfidence = 0.70
        check(
            "a mid confidence clears common/uncommon but not enthusiast+",
            midConfidence >= RarityTier.uncommon.requiredConfidence && midConfidence < RarityTier.enthusiast.requiredConfidence
        )

        // NOTE: "image cache hit avoids a second recognition call" isn't
        // covered here — both the cache check and the recognize-car call
        // require a live, authenticated Supabase session and network
        // access, and CarRecognitionService has no mockable network seam
        // today. Verifying that end-to-end needs either a real device/
        // simulator run against a live (or locally-run) Supabase project,
        // or introducing a protocol-based seam for CarRecognitionService/
        // RecognitionCacheService purely for testing — not done here to
        // keep this change focused.

        return failures
    }
}

/// Convenience entry point matching the naming callers will look for.
func runCarDefinitionMatchingAndScoringSelfChecks() -> [String] {
    CarDefinitionMatchingExamples.run()
}
#endif
