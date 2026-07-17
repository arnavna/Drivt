import Foundation
import Combine

@MainActor
final class MySpotsViewModel: ObservableObject {
    typealias Scope = GameService.GameSpotsScope

    @Published private(set) var entries: [MyGameSpotEntry] = []
    @Published private(set) var isLoading = false
    @Published private(set) var isLoadingMore = false
    @Published var errorMessage: String?
    @Published var scope: Scope = .mine

    /// True as long as the most recently loaded page of the "Everyone"
    /// scope came back full — see `GarageViewModel.hasMorePages` for the
    /// same pattern. `.mine` is always fetched in full up front (see
    /// `GameService.fetchClaimedSpots`), so this is always `false` there.
    @Published private(set) var hasMorePages = false

    let gameID: UUID
    private let gameService = GameService()

    /// Next page of the "Everyone" scope to fetch — `0`-indexed, matching
    /// `GameService.fetchClaimedSpots(page:)`. Reset on every fresh `load()`.
    private var nextPage = 0

    init(gameID: UUID) {
        self.gameID = gameID
    }

    func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            switch scope {
            case .mine:
                entries = try await gameService.fetchClaimedSpots(gameID: gameID, scope: scope)
                nextPage = 0
                hasMorePages = false
            case .everyone:
                let page0 = try await gameService.fetchClaimedSpots(gameID: gameID, scope: scope, page: 0)
                entries = page0
                nextPage = 1
                hasMorePages = page0.count == GameService.claimedSpotsPageSize
            }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Fetches the next page of the "Everyone" scope and appends it —
    /// called when the list's trailing loader row appears, same pattern as
    /// `HomeViewModel.loadMoreFriendActivities()` / `GarageViewModel
    /// .loadMoreSpots()`. No-op for `.mine`, which has no pages to load.
    func loadMore() async {
        guard scope == .everyone, hasMorePages, !isLoadingMore, !isLoading else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let newEntries = try await gameService.fetchClaimedSpots(gameID: gameID, scope: scope, page: nextPage)
            entries.append(contentsOf: newEntries)
            nextPage += 1
            hasMorePages = newEntries.count == GameService.claimedSpotsPageSize
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Rarity groups, ultra rare first — an "Unrated" group (no catalog
    /// match) trails at the bottom rather than being dropped. Always
    /// grouped this way regardless of scope. Within each group, entries
    /// sort alphabetically by make — the underlying fetch orders by
    /// `created_at desc` (recency, needed for "Everyone"'s paging), which
    /// isn't the order this list is meant to be browsed in.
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

        func sortedByMake(_ group: [MyGameSpotEntry]) -> [MyGameSpotEntry] {
            group.sorted { $0.spot.make.localizedCaseInsensitiveCompare($1.spot.make) == .orderedAscending }
        }

        var groups = RarityTier.allCases.reversed().compactMap { tier -> (String, [MyGameSpotEntry])? in
            guard let group = byTier[tier], !group.isEmpty else { return nil }
            return (tier.displayName, sortedByMake(group))
        }
        if !unrated.isEmpty {
            groups.append(("Unrated", sortedByMake(unrated)))
        }
        return groups
    }
}
