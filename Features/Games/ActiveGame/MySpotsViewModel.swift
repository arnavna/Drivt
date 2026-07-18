import Foundation
import Combine
import Supabase
import Nuke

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

    /// The scope `entries` currently reflects (`nil` before any load) — lets
    /// a cache hydrate fire only when the list is empty or showing the *other*
    /// scope, so a plain refresh of the scope already on screen never flickers
    /// back through stale cache.
    private var entriesScope: Scope?

    /// Warms `ImagePipeline.shared`'s disk/memory cache for thumbnail URLs as
    /// soon as they're known (cache hydration or network load), so rows —
    /// including a freshly expanded "Show all (24)" section — don't fire cold
    /// image loads on scroll. Same pattern as `HomeViewModel`.
    private let imagePrefetcher = ImagePrefetcher()

    init(gameID: UUID) {
        self.gameID = gameID
        // Non-blocking, off the caller's frame — paints last-known `.mine`
        // rows (the default scope) immediately while `load()` revalidates via
        // the view's `.task`. The `entriesScope` guard inside makes the order
        // safe whichever of the two resolves first.
        Task { [weak self] in
            await self?.hydrateFromCache(for: .mine)
        }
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
        let requestScope = scope
        // Stale-while-revalidate: paint this scope's cached rows before the
        // network round-trip. A no-op when the list already shows this scope
        // (e.g. pull-to-refresh) — see `entriesScope`.
        await hydrateFromCache(for: requestScope)

        isLoading = true
        defer { isLoading = false }
        do {
            let fetched = try await gameService.fetchClaimedSpots(gameID: gameID, scope: requestScope)
            // `.task(id: scope)` cancels this load when the user flips scope
            // again mid-flight — don't let a superseded response overwrite the
            // scope now on screen.
            try Task.checkCancellation()
            entries = fetched
            entriesScope = requestScope
            errorMessage = nil
            await resolveActivityIDs(for: entries)
            preheatImages(for: entries)
            saveSnapshot(for: requestScope)
        } catch is CancellationError {
            // Superseded by a newer scope's load — leave `entries` untouched.
        } catch {
            // Network failure leaves whatever hydrated cache / previous rows
            // are already on screen, never wiping them — same SWR posture as
            // `HomeViewModel.performLoadHomeFeed`.
            errorMessage = error.localizedDescription
        }
    }

    /// Reads the last-saved snapshot for `scope` and paints it, unless the
    /// list already reflects that scope (`entriesScope`) or a newer load has
    /// moved on. Best-effort — a miss just means the normal fetch fills the
    /// list a beat later.
    private func hydrateFromCache(for scope: Scope) async {
        guard entriesScope != scope,
              let userID = try? await supabase.auth.session.user.id,
              let snapshot = await MyGameSpotsSnapshot.load(userID: userID, gameID: gameID, scope: scope)
        else { return }
        // Re-check after the disk read: a fresh network load (or a further
        // scope switch) may have landed first — never stomp it with stale
        // cache.
        guard entriesScope != scope, self.scope == scope else { return }
        entries = snapshot.entries.map { $0.toEntry() }
        activityIDsBySpot.merge(snapshot.activityIDsBySpot) { _, new in new }
        entriesScope = scope
        preheatImages(for: entries)
    }

    /// Snapshots the current rows + activity-id map for `scope` and writes it
    /// off the main thread. Values are captured synchronously on the actor so
    /// a later scope switch can't change what gets saved for this one.
    private func saveSnapshot(for scope: Scope) {
        let snapshot = MyGameSpotsSnapshot(
            entries: entries.map(MyGameSpotsSnapshot.CachedEntry.init),
            activityIDsBySpot: activityIDsBySpot
        )
        Task { [gameID] in
            guard let userID = try? await supabase.auth.session.user.id else { return }
            snapshot.save(userID: userID, gameID: gameID, scope: scope)
        }
    }

    private func preheatImages(for entries: [MyGameSpotEntry]) {
        let urls = entries.compactMap { $0.spot.imageURL }.compactMap(URL.init)
        imagePrefetcher.startPrefetching(with: urls)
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
