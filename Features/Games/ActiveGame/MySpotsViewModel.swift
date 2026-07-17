import Foundation
import Combine

@MainActor
final class MySpotsViewModel: ObservableObject {
    typealias Scope = GameService.GameSpotsScope

    @Published private(set) var entries: [MyGameSpotEntry] = []
    @Published private(set) var isLoading = false
    @Published var errorMessage: String?
    @Published var scope: Scope = .mine

    /// Keyed by `car_spots.id` → its `car_spotted` activity row id, same
    /// purpose and fallback-to-spot-id-on-miss reasoning as
    /// `ActiveGameViewModel.activityIDsBySpot` / `GarageViewModel
    /// .activityIDsBySpot`. Rows need this to open a real, commentable
    /// detail sheet.
    @Published private(set) var activityIDsBySpot: [UUID: UUID] = [:]

    let gameID: UUID
    private let gameService = GameService()
    private let activityService = ActivityService()

    init(gameID: UUID) {
        self.gameID = gameID
    }

    /// Both scopes fetch in full, up front — no server-side paging.
    /// `.everyone` used to page (`hasMorePages`/`loadMore()`), but that
    /// fought with the per-tier "show `sectionPreviewCount`, expand" client-
    /// side cap (`MySpotsView.visibleEntries(for:)`): two different
    /// truncation mechanisms stepping on each other. A game's total
    /// claimed-car count is small/bounded either way (same reasoning
    /// already used for `GameService.fetchGamePointsHistory`), so fetching
    /// everything up front is cheap and truncation is 100% the per-tier
    /// UI cap from here on.
    func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            entries = try await gameService.fetchClaimedSpots(gameID: gameID, scope: scope)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        await resolveActivityIDs(for: entries)
    }

    /// Best-effort, same reasoning as `ActiveGameViewModel`'s own version of
    /// this fetch — a hiccup here just leaves the affected spots falling
    /// back to their own spot id (comments show 0 / can't post) rather than
    /// blocking the rest of the list.
    private func resolveActivityIDs(for loadedEntries: [MyGameSpotEntry]) async {
        guard !loadedEntries.isEmpty else { return }
        let resolved = (try? await activityService.fetchActivityIDs(forSpotIDs: loadedEntries.map(\.spotID))) ?? [:]
        activityIDsBySpot.merge(resolved) { _, new in new }
    }

    /// Rarity groups, ultra rare first — an "Unrated" group (no catalog
    /// match) trails at the bottom rather than being dropped. Always
    /// grouped this way regardless of scope. Within each group, entries
    /// sort alphabetically by make — the underlying fetch orders by
    /// `created_at desc` (recency), which isn't the order this list is
    /// meant to be browsed in.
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
