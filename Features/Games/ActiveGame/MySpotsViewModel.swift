import Foundation
import Combine

@MainActor
final class MySpotsViewModel: ObservableObject {
    enum SortMode: String, CaseIterable {
        case rarity = "Rarity"
        case brand = "Brand"
    }

    @Published private(set) var entries: [MyGameSpotEntry] = []
    @Published private(set) var isLoading = false
    @Published var errorMessage: String?
    @Published var sortMode: SortMode = .rarity

    let gameID: UUID
    private let gameService = GameService()

    init(gameID: UUID) {
        self.gameID = gameID
    }

    func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            entries = try await gameService.fetchMySpots(gameID: gameID)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Rarity groups, ultra rare first — an "Unrated" group (no catalog
    /// match) trails at the bottom rather than being dropped. Only
    /// consulted in `.rarity` sort mode.
    var groupedByRarity: [(title: String, entries: [MyGameSpotEntry])] {
        var byTier: [RarityTier: [MyGameSpotEntry]] = [:]
        var unrated: [MyGameSpotEntry] = []
        for entry in entries {
            if let tier = entry.rarityTier {
                byTier[tier, default: []].append(entry)
            } else {
                unrated.append(entry)
            }
        }

        var groups = RarityTier.allCases.reversed().compactMap { tier -> (String, [MyGameSpotEntry])? in
            guard let group = byTier[tier], !group.isEmpty else { return nil }
            return (tier.displayName, group)
        }
        if !unrated.isEmpty {
            groups.append(("Unrated", unrated))
        }
        return groups
    }

    /// Flat, alphabetical by make then model — no sub-grouping (a car-
    /// collecting game realistically won't span enough distinct brands in
    /// one game to need letter-section headers the way Contacts does).
    var sortedByBrand: [MyGameSpotEntry] {
        entries.sorted { lhs, rhs in
            let makeComparison = lhs.spot.make.localizedCaseInsensitiveCompare(rhs.spot.make)
            if makeComparison != .orderedSame { return makeComparison == .orderedAscending }
            return lhs.spot.model.localizedCaseInsensitiveCompare(rhs.spot.model) == .orderedAscending
        }
    }
}
