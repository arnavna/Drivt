import Foundation
import Supabase

/// Reads the car rarity/points catalog (`rarity_tiers`, `car_definitions`)
/// and matches an AI recognition result against it. Read-only from the
/// app's perspective — the catalog itself is seeded/expanded via Supabase
/// migrations, not written to by the app.
struct CarDefinitionService {
    /// How closely a spot matched its `CarDefinition` — most callers only
    /// care whether it's `nil` or not, but `SpotScoringService` uses this
    /// to decide the high-confidence-exact-model bonus (see its doc
    /// comment) without needing to re-run the matching logic itself.
    enum MatchQuality: Sendable, Equatable {
        /// make + model + year range + trim all matched.
        case exactWithTrim
        /// make + model + year range matched; trim didn't (or wasn't given).
        case makeModelYear
        /// make + model matched; the estimated year range didn't overlap
        /// any candidate's year range (or no range was given).
        case makeModel
        /// No exact make+model row existed, but a candidate's own model
        /// name was fully contained in the guess (e.g. catalog has "CR-V",
        /// guess was "CR-V Hybrid") — see `bestMatch`'s fuzzy fallback
        /// tier. Never counts as an "exact model" for scoring purposes
        /// (see `SpotScoringService`'s doc comment), same as `.makeModel`.
        case fuzzyModel
        /// No make/model match at all — fell back to a generic, always-
        /// `.common`-tier placeholder keyed only on body style.
        case bodyStyleOnly
    }

    struct Match: Sendable {
        let definition: CarDefinition
        let quality: MatchQuality
    }

    /// Fetches all rarity tiers, in display order.
    func fetchRarityTiers() async throws -> [RarityTierInfo] {
        try await supabase
            .from("rarity_tiers")
            .select()
            .order("sort_order")
            .execute()
            .value
    }

    /// Fetches every active catalog entry (including base points, joined
    /// in from `rarity_tiers` by the `car_definitions_with_points` view).
    /// The catalog is small today (a few dozen rows) so fetching it whole
    /// and matching client-side is simplest; once it grows into the
    /// thousands this should move to a server-side query (e.g. an RPC
    /// that does the make/model/year filtering in Postgres instead).
    func fetchActiveCarDefinitions() async throws -> [CarDefinition] {
        try await supabase
            .from("car_definitions_with_points")
            .select()
            .eq("is_active", value: true)
            .execute()
            .value
    }

    /// Single-row lookup by id — used by `GameProgressService` to resolve
    /// a spot's matched car (rarity tier, make/model) against a game's
    /// win condition without re-fetching the whole catalog.
    func fetchDefinition(id: UUID) async throws -> CarDefinition? {
        let rows: [CarDefinition] = try await supabase
            .from("car_definitions_with_points")
            .select()
            .eq("id", value: id)
            .limit(1)
            .execute()
            .value
        return rows.first
    }

    /// A single row's worth of data needed to resolve a garage car's
    /// silhouette — just the columns that matter, not the full
    /// `CarDefinition` (rarity/tags/etc. aren't needed for this and
    /// shouldn't be fetched just to render a card).
    struct SilhouetteLookupRow: Decodable, Sendable {
        let make: String
        let model: String
        let silhouetteType: String?

        enum CodingKeys: String, CodingKey {
            case make, model
            case silhouetteType = "silhouette_type"
        }
    }

    /// Fetches (make, model, silhouette_type) for the whole active catalog
    /// — what `GarageViewModel` needs to match an owned/dream `GarageCar`
    /// (which has no direct link to `car_definitions`) to a silhouette
    /// image by make/model, without fetching every other column.
    func fetchSilhouetteLookup() async throws -> [SilhouetteLookupRow] {
        try await supabase
            .from("car_definitions")
            .select("make, model, silhouette_type")
            .eq("is_active", value: true)
            .execute()
            .value
    }

    /// Distinct make/model pairs across the active catalog, deduped so a
    /// model with multiple year-range/trim rows (e.g. base Civic + Civic
    /// Type R) only shows once, and excluding the generic body-style
    /// fallback rows (not real cars a game could target) — what the
    /// "specific car" game-target picker needs, not the full row-level
    /// catalog.
    func fetchDistinctMakeModels() async throws -> [(make: String, model: String)] {
        let definitions = try await fetchActiveCarDefinitions()
        var seen = Set<String>()
        var result: [(make: String, model: String)] = []
        for definition in definitions.sorted(by: { $0.make == $1.make ? $0.model < $1.model : $0.make < $1.make }) {
            guard definition.make.lowercased() != "generic" else { continue }
            let key = "\(definition.make.lowercased())|\(definition.model.lowercased())"
            guard seen.insert(key).inserted else { continue }
            result.append((make: definition.make, model: definition.model))
        }
        return result
    }

    /// Distinct makes across the active catalog (case-insensitive dedupe,
    /// excluding the generic body-style-only placeholder rows) — the DB
    /// half of the make picker's option list. Callers merge this with
    /// `CarCatalog.supplementalMakes` so brands without catalog entries yet
    /// still show up.
    func fetchDistinctMakes() async throws -> [String] {
        let definitions = try await fetchActiveCarDefinitions()
        var seen = Set<String>()
        var result: [String] = []
        for definition in definitions.sorted(by: { $0.make < $1.make }) {
            guard definition.make.lowercased() != "generic" else { continue }
            guard seen.insert(definition.make.lowercased()).inserted else { continue }
            result.append(definition.make)
        }
        return result
    }

    /// Finds the best catalog match for an AI recognition result. Never
    /// throws on "nothing matched" — a `nil` result just means no catalog
    /// entry applies (generic/unrated spot), which is an expected, normal
    /// outcome, not an error.
    func findBestCarDefinitionMatch(for result: CarRecognitionResult) async throws -> Match? {
        try await findBestCarDefinitionMatch(
            make: result.make,
            model: result.model,
            // The AI no longer identifies trim (see CarRecognitionResult) —
            // always nil here, same as the submit-time re-match.
            trim: nil,
            estimatedYearStart: result.estimatedYearStart,
            estimatedYearEnd: result.estimatedYearEnd,
            bodyStyle: result.bodyStyle
        )
    }

    /// Same as above, but for matching against arbitrary make/model/trim —
    /// used at submit time to re-match the user-confirmed make/model
    /// against the catalog. Callers should pass the AI's own `trim`, not a
    /// user-typed one: a user typing a higher-rarity trim (e.g. "M3" on a
    /// photo the AI only confirmed as "3 Series") must not silently
    /// upgrade the match to that trim's catalog entry — see
    /// `CameraSpottingViewModel.submit`.
    func findBestCarDefinitionMatch(
        make: String,
        model: String,
        trim: String?,
        estimatedYearStart: Int?,
        estimatedYearEnd: Int?,
        bodyStyle: String?
    ) async throws -> Match? {
        let candidates = try await fetchActiveCarDefinitions()
        return Self.bestMatch(
            among: candidates,
            make: make,
            model: model,
            trim: trim,
            estimatedYearStart: estimatedYearStart,
            estimatedYearEnd: estimatedYearEnd,
            bodyStyle: bodyStyle
        )
    }

    /// The actual matching logic, kept pure/synchronous and separate from
    /// the network fetch so it's directly testable against a fixed
    /// candidate list — see `CarDefinitionMatchingExamples`.
    ///
    /// Fallback order (safe-by-default — never guesses upward):
    /// 1. make + model + year-range-overlap + trim
    /// 2. make + model + year-range-overlap
    /// 3. make + model only (year range didn't overlap, or wasn't given)
    /// 4. fuzzy make + model — no candidate's model string exactly equals
    ///    the guess, but some candidate's model *words* are all contained
    ///    in the guess's words (e.g. catalog "CR-V", guess "CR-V Hybrid").
    ///    Directional on purpose: only ever "guess contains catalog
    ///    entry," never the reverse — a vague guess ("Corvette") must
    ///    never resolve to a more specific/rarer trim row ("Corvette
    ///    Z06") that happens to contain extra words the guess never said.
    ///    See `fuzzyModelMatch`.
    /// 5. body style only, against the generic `.common`-tier placeholder
    ///    rows seeded for exactly this case — never a specific real car,
    ///    since guessing a specific model from body style alone would
    ///    risk awarding a real car's rarity tier to an unidentified one
    /// 6. `nil` — no basis to match anything
    static func bestMatch(
        among candidates: [CarDefinition],
        make: String,
        model: String,
        trim: String?,
        estimatedYearStart: Int?,
        estimatedYearEnd: Int?,
        bodyStyle: String?
    ) -> Match? {
        let normalizedMake = normalize(make)
        let normalizedModel = normalize(model)

        let makeModelMatches = candidates.filter {
            normalize($0.make) == normalizedMake && normalize($0.model) == normalizedModel
        }

        if !makeModelMatches.isEmpty {
            let yearMatches = makeModelMatches.filter {
                $0.overlaps(estimatedYearStart: estimatedYearStart, estimatedYearEnd: estimatedYearEnd)
            }
            let pool = yearMatches.isEmpty ? makeModelMatches : yearMatches

            if let trim, !trim.trimmingCharacters(in: .whitespaces).isEmpty {
                let normalizedTrim = normalize(trim)
                if let exact = pool.first(where: { $0.trim.map(normalize) == normalizedTrim }) {
                    return Match(definition: exact, quality: .exactWithTrim)
                }
            }

            if let yearMatch = yearMatches.first {
                return Match(definition: yearMatch, quality: .makeModelYear)
            }
            return Match(definition: makeModelMatches[0], quality: .makeModel)
        }

        if let fuzzy = fuzzyModelMatch(
            among: candidates, normalizedMake: normalizedMake, model: model,
            estimatedYearStart: estimatedYearStart, estimatedYearEnd: estimatedYearEnd
        ) {
            return Match(definition: fuzzy, quality: .fuzzyModel)
        }

        if let bodyStyle, !bodyStyle.trimmingCharacters(in: .whitespaces).isEmpty {
            let normalizedBodyStyle = normalize(bodyStyle)
            if let generic = candidates.first(where: {
                normalize($0.make) == "generic" && $0.bodyStyle.map(normalize) == normalizedBodyStyle
            }) {
                return Match(definition: generic, quality: .bodyStyleOnly)
            }
        }

        return nil
    }

    /// Finds the best same-make candidate whose model *words* are all
    /// contained within the guess's model words — reuses
    /// `CarRecognitionService.normalizedTokens`, the same word-splitting
    /// already used for the AI-edit-compatibility check, so both places
    /// agree on what counts as "the same word." Directional: a
    /// candidate's tokens must be a subset of the guess's tokens, never
    /// the other way around, so a short/vague guess can't match a longer,
    /// more specific (and possibly rarer) catalog entry it never actually
    /// named. When more than one candidate qualifies (e.g. guess is
    /// "Corvette Stingray Convertible" and both "Corvette" and "Corvette
    /// Stingray" rows exist), prefers the most specific — the one with
    /// the most words, i.e. the closest match still fully justified by
    /// what the guess said — the same way an exact match already prefers
    /// a year-overlapping row over a same-make-model one that doesn't.
    private static func fuzzyModelMatch(
        among candidates: [CarDefinition], normalizedMake: String, model: String,
        estimatedYearStart: Int?, estimatedYearEnd: Int?
    ) -> CarDefinition? {
        let guessTokens = CarRecognitionService.normalizedTokens(model)
        guard !guessTokens.isEmpty else { return nil }

        let qualifying = candidates.filter { candidate in
            guard normalize(candidate.make) == normalizedMake else { return false }
            let candidateTokens = CarRecognitionService.normalizedTokens(candidate.model)
            return !candidateTokens.isEmpty && candidateTokens.isSubset(of: guessTokens)
        }
        guard !qualifying.isEmpty else { return nil }

        let yearMatches = qualifying.filter {
            $0.overlaps(estimatedYearStart: estimatedYearStart, estimatedYearEnd: estimatedYearEnd)
        }
        let pool = yearMatches.isEmpty ? qualifying : yearMatches

        return pool.max(by: {
            CarRecognitionService.normalizedTokens($0.model).count < CarRecognitionService.normalizedTokens($1.model).count
        })
    }

    /// Case- *and* diacritic-insensitive on purpose: the AI has returned a
    /// real car's accented spelling (e.g. "Huracán") against a catalog
    /// entry stored plain-ASCII ("Huracan"), and an exact-string compare
    /// silently failed the match — the spot fell all the way through to
    /// the generic body-style fallback, a rare-tier Lamborghini scored
    /// like an unidentified common car. `.folding` handles this the same
    /// way regardless of which side (AI output, catalog data, a user's
    /// typed edit) has the accent, so this isn't a fix for one car name,
    /// it's a fix for the whole class of them (Königsegg, Citroën, an
    /// accented trim name, anything).
    private static func normalize(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
