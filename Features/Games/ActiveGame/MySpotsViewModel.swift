import Foundation
import Combine

@MainActor
final class MySpotsViewModel: ObservableObject {
    typealias Scope = GameService.GameSpotsScope

    @Published private(set) var entries: [MyGameSpotEntry] = []
    @Published private(set) var isLoading = false
    @Published var errorMessage: String?
    @Published var scope: Scope = .mine

    let gameID: UUID
    private let gameService = GameService()

    init(gameID: UUID) {
        self.gameID = gameID
    }

    func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            entries = try await gameService.fetchClaimedSpots(gameID: gameID, scope: scope)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Rarity groups, ultra rare first — an "Unrated" group (no catalog
    /// match) trails at the bottom rather than being dropped. Always
    /// grouped this way regardless of scope — brand sorting was cut, it
    /// didn't earn its keep against a game-collecting list this size.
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
}
