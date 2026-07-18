import Foundation
import Combine
import Auth
import Supabase
import Nuke

@MainActor
final class GarageViewModel: ObservableObject {
    @Published private(set) var profile: Profile?
    @Published private(set) var ownedCars: [GarageCar] = []
    @Published private(set) var dreamCars: [GarageCar] = []
    /// Loaded a page (`GarageService.spotsPageSize`) at a time, most recent
    /// first — see `spotsCount` for the true total (shown in the "Spotted"
    /// stat) and `loadMoreSpots()` for paging.
    @Published private(set) var spots: [Spot] = []
    /// True total spot count, fetched separately via a `head`-only count
    /// query so displaying the "Spotted" stat doesn't require pulling every
    /// spot (image URL included) the user has ever logged.
    @Published private(set) var spotsCount = 0
    /// Keyed by spot ID — aggregated like count + "did I like this",
    /// see `SpotLikeService.fetchLikeSummaries`.
    @Published private(set) var likeSummaries: [UUID: SpotLikeSummary] = [:]
    /// Keyed by `car_spots.id` → its `car_spotted` activity row id — see
    /// `ActivityService.fetchActivityIDs(forSpotIDs:)`. Needed to key
    /// comments (which reference `activities.id`, not the spot id) for
    /// `ActivityCarSpotCard`'s Detail Mode; see `spotActivity(for:)`.
    @Published private(set) var activityIDsBySpot: [UUID: UUID] = [:]
    /// Comment count per spot, keyed by the activity id in
    /// `activityIDsBySpot` (matches `InlineCommentsSection`'s
    /// `activityID`) — populated alongside `spots`, kept in sync afterward
    /// by `setCommentCount` as comments are posted/deleted.
    @Published private(set) var commentCounts: [UUID: Int] = [:]
    @Published private(set) var friendsCount = 0
    /// Keyed by car ID — used for badge display on cards.
    @Published private(set) var modifications: [UUID: [CarModification]] = [:]
    /// Keyed by "lowercased(make)|lowercased(model)" — resolves an owned/
    /// dream `GarageCar` (which has no direct link to `car_definitions`)
    /// to its catalog silhouette. Missing entry means no match, same as a
    /// blank `silhouette_type` — both render a neutral placeholder icon
    /// (see `CarSilhouetteView`), never an invented guess.
    private var silhouetteByMakeModel: [String: String] = [:]

    /// Whether this view model is showing the signed-in user's own garage.
    /// `true` until `load()` resolves when `targetUserID` is non-nil (in
    /// case the caller opened their own id via a profile preview) — the UI
    /// should generally gate on this only after the initial load completes.
    @Published private(set) var isCurrentUser: Bool
    /// `user_settings.stats_private` for `targetUserID` — irrelevant
    /// (`false`) when `isCurrentUser`.
    @Published private(set) var isPrivate = false
    /// Whether the signed-in user has an accepted friendship with
    /// `targetUserID` — irrelevant (`false`) when `isCurrentUser`.
    @Published private(set) var isFriends = false
    /// Whether the signed-in user has already sent `targetUserID` a pending
    /// friend request — drives the profile header's "Add Friend"/"Pending"
    /// button. Irrelevant (`false`) when `isCurrentUser`.
    @Published private(set) var hasPendingFriendRequest = false
    /// The `friendships` row id for the accepted friendship with
    /// `targetUserID` — populated alongside `isFriends`, used by
    /// `removeFriend()`. `nil` when not friends or when `isCurrentUser`.
    @Published private(set) var activeFriendshipID: UUID?

    @Published var isLoading = false
    @Published var isLoadingMore = false
    /// True as long as the most recently loaded page of `spots` came back
    /// full — see `HomeViewModel.hasMorePages` for the same pattern. Reset
    /// implicitly on every fresh `load()`.
    @Published private(set) var hasMorePages = true
    @Published var loadErrorMessage: String?
    @Published var actionErrorMessage: String?

    private let garageService = GarageService()
    private let userService = UserService()
    private let carDefinitionService = CarDefinitionService()
    private let spotLikeService = SpotLikeService()
    private let friendService = FriendService()
    private let activityService = ActivityService()
    private let commentService = CommentService()

    /// `nil` means "the signed-in user's own garage" (the tab-bar entry
    /// point). A concrete id drives the other-user path in `performLoad()`,
    /// used when this view model backs a profile preview.
    private let targetUserID: UUID?

    /// Next page of `spots` to fetch — `0`-indexed, matching
    /// `GarageService.fetchSpots(page:)`/`fetchSpots(spotterID:page:)`.
    private var nextSpotsPage = 0

    /// The in-flight `load()` call, if any — cancelled before a new one
    /// starts so `.task` (on appear) and `.refreshable` (pull-to-refresh)
    /// racing each other can't interleave and overwrite state out of order.
    private var loadTask: Task<Void, Never>?

    /// Egress + layout guard for the appear/tab-switch path — same rationale
    /// as `HomeViewModel.lastFetchTime`. The Garage tab's `.task` re-fires
    /// every time the tab is re-selected, but this `@StateObject` instance
    /// (and thus this timestamp) survives across switches. `loadIfStale()`
    /// (the appear path) skips the reload within `appearRefreshCooldown`,
    /// leaving the cars/spots grids, the loaded spot pages, and scroll
    /// position untouched instead of collapsing the Spotted grid back to
    /// page 0. Stamped by `performLoad` on every fetch, so pull-to-refresh
    /// and Retry (which call `load()` directly, ungated) also reset the
    /// clock. A profile-preview sheet gets a fresh view model per open
    /// (`lastFetchTime == nil`), so it always loads.
    private var lastFetchTime: Date?
    private static let appearRefreshCooldown: TimeInterval = 5 * 60

    /// Same purpose as `lastFetchTime`, but for the Spotted tab's own lazy
    /// load — see `loadSpottedCarsIfNeeded()`. `nil` until the Spotted tab
    /// has been opened at least once.
    private var spotsLastFetchTime: Date?
    /// Set the first time `loadSpottedCarsIfNeeded()` runs, so the cache
    /// read only happens once per view-model lifetime instead of on every
    /// tab re-visit (a real network reload past the cooldown should never
    /// re-paint over already-fresher in-memory state with a stale cache read).
    private var hasHydratedSpotsFromCache = false

    /// Warms Nuke's cache for car thumbnails as soon as their URLs are
    /// known — same purpose as `HomeViewModel.imagePrefetcher`. Spot photos
    /// are preheated separately by `preheatSpotImages()`, since they now
    /// load on their own lazy schedule (see `loadSpottedCars()`).
    private let imagePrefetcher = ImagePrefetcher()

    init(targetUserID: UUID? = nil) {
        self.targetUserID = targetUserID
        self.isCurrentUser = targetUserID == nil
        // Only the signed-in user's own garage is cached — see
        // `GarageFeedSnapshot`'s doc for why the profile-preview path
        // (targetUserID != nil) always fetches fresh instead. Off the main
        // thread and non-blocking — see `hydrateFromCache()`.
        if targetUserID == nil {
            Task { [weak self] in
                await self?.hydrateFromCache()
            }
        }
    }

    /// Reads the last-saved `GarageFeedSnapshot` (if any) — same stale-
    /// while-revalidate pattern as `HomeViewModel.hydrateFromCache()`.
    /// `loadIfStale()`/`load()` still run via `GarageView`'s `.task`
    /// immediately after (and may race ahead of this disk read) and
    /// overwrite this once the network call resolves.
    private func hydrateFromCache() async {
        guard let userID = try? await supabase.auth.session.user.id,
              let snapshot = await GarageFeedSnapshot.load(userID: userID)
        else { return }
        // Never stomp a network load that already landed — see
        // `HomeViewModel.hydrateFromCache()`'s same guard.
        guard ownedCars.isEmpty, dreamCars.isEmpty else { return }
        profile = snapshot.profile
        ownedCars = snapshot.ownedCars
        dreamCars = snapshot.dreamCars
        spotsCount = snapshot.spotsCount
        friendsCount = snapshot.friendsCount
        preheatCarImages()
    }

    /// Warms the image pipeline for every owned/dream car currently loaded
    /// — called after both a cache hydration and a fresh `loadOwnGarage()`.
    private func preheatCarImages() {
        let urls = (ownedCars.map(\.imageURL) + dreamCars.map(\.imageURL))
            .compactMap { $0 }
            .compactMap(URL.init)
        imagePrefetcher.startPrefetching(with: urls)
    }

    /// Warms the image pipeline for every spot photo currently loaded in the
    /// Spotted grid — called after both a Spotted-tab cache hydration and a
    /// fresh `loadSpottedCars()`. Kept separate from `preheatCarImages()`
    /// since spot photos now load on their own lazy schedule.
    private func preheatSpotImages() {
        let urls = spots.compactMap(\.imageURL).compactMap(URL.init)
        imagePrefetcher.startPrefetching(with: urls)
    }

    /// Reads the last-saved `GarageSpotsSnapshot` (if any) — same stale-
    /// while-revalidate pattern as `hydrateFromCache()`, scoped to the
    /// Spotted tab's own lazy load. `loadSpottedCarsIfNeeded()` calls this
    /// once, then `loadSpottedCars()` (network) immediately after, which may
    /// resolve first; the emptiness guard makes that safe either way.
    private func hydrateSpotsFromCache() async {
        guard let userID = try? await supabase.auth.session.user.id,
              let snapshot = await GarageSpotsSnapshot.load(userID: userID)
        else { return }
        guard spots.isEmpty else { return }
        spots = snapshot.spots
        likeSummaries = snapshot.likeSummaries
        activityIDsBySpot = snapshot.activityIDsBySpot
        commentCounts = snapshot.commentCounts
        nextSpotsPage = 1
        hasMorePages = snapshot.spots.count == GarageService.spotsPageSize
        preheatSpotImages()
    }

    /// The catalog silhouette to render for this car, matched by
    /// make/model (case-insensitive) against `car_definitions` — `nil`
    /// when there's no match, which `CarSilhouetteView` renders as a
    /// neutral placeholder icon.
    func silhouetteType(for car: GarageCar) -> String? {
        silhouetteByMakeModel["\(car.make.lowercased())|\(car.model.lowercased())"]
    }

    /// Appear/tab-switch entry point (called by `GarageView`'s `.task`).
    /// Skips the reload on a quick tab round-trip within `appearRefreshCooldown`
    /// so the cars/spots grids and scroll position stay untouched — see
    /// `lastFetchTime`. Pull-to-refresh and the error Retry button call
    /// `load()` directly instead, so those explicit gestures always reload.
    func loadIfStale() async {
        let withinCooldown = lastFetchTime.map { Date().timeIntervalSince($0) < Self.appearRefreshCooldown } ?? false
        guard !withinCooldown else { return }
        await load()
    }

    /// Loads profile, cars, spot count, and friend count in parallel;
    /// modification badges are fetched afterward but fire-and-forget (see
    /// `loadOwnGarage()`), so they don't hold up `isLoading`.
    func load() async {
        loadTask?.cancel()
        let task = Task { [weak self] in
            guard let self else { return }
            await self.performLoad()
        }
        loadTask = task
        await task.value
    }

    private func performLoad() async {
        isLoading = true
        // Stamped up front (like `HomeViewModel.performLoadHomeFeed`) so the
        // appear cooldown measures from when a fetch starts, and repeated
        // failed reloads can't hammer the backend — see `lastFetchTime`.
        lastFetchTime = Date()
        defer { isLoading = false }
        do {
            let signedInUserID = try? await supabase.auth.session.user.id
            let resolvedIsCurrentUser = targetUserID == nil || targetUserID == signedInUserID
            isCurrentUser = resolvedIsCurrentUser

            if resolvedIsCurrentUser {
                try await loadOwnGarage()
            } else if let targetUserID {
                try await loadOtherGarage(userID: targetUserID)
            }
        } catch is CancellationError {
            // Superseded by a newer load() call, or the view disappeared
            // mid-fetch — expected, not a user-facing failure.
        } catch {
            loadErrorMessage = error.localizedDescription
        }
    }

    private func loadOwnGarage() async throws {
        let userID = try await supabase.auth.session.user.id
        async let profileTask = userService.fetchProfile()
        async let carsTask = garageService.fetchCars()
        // Just the total count (a `head`-only query) for the "Spotted" stat
        // — the actual Spotted grid (`spots`) is loaded lazily, only once
        // the user opens that tab. See `loadSpottedCarsIfNeeded()`.
        async let spotsCountTask = garageService.fetchSpotsCount(spotterID: userID)
        async let friendsTask = garageService.fetchFriendsCount()
        // Best-effort: a hiccup here should never block loading the
        // garage itself, just leave cards on the neutral placeholder icon.
        async let silhouettesTask = (try? await carDefinitionService.fetchSilhouetteLookup()) ?? []

        let (profile, cars, spotsCount, friendsCount, silhouettes) = try await (
            profileTask, carsTask, spotsCountTask, friendsTask, silhouettesTask
        )
        try Task.checkCancellation()
        self.profile = profile
        self.ownedCars = cars.filter { $0.carType == .owned }
        self.dreamCars = cars.filter { $0.carType == .dream }
        self.spotsCount = spotsCount
        self.friendsCount = friendsCount
        self.isPrivate = false
        self.isFriends = false
        self.hasPendingFriendRequest = false
        applySilhouettes(silhouettes)
        loadErrorMessage = nil

        GarageFeedSnapshot(
            profile: profile,
            ownedCars: ownedCars,
            dreamCars: dreamCars,
            spotsCount: spotsCount,
            friendsCount: friendsCount
        ).save(userID: userID)
        preheatCarImages()

        // Fired without being awaited here — modification badges are
        // best-effort decoration on cards that are already fully rendered
        // by this point (profile/cars/counts above are all this screen's
        // shell actually needs). Awaiting it inline used to hold
        // `loadOwnGarage()` open (and therefore `performLoad()`'s
        // `isLoading` flip) on one more sequential round-trip after
        // everything visible had already landed, which is what made the
        // Cars/Dream tabs' content-reload dimming overlay linger a beat
        // longer than Home/Games' equivalent loads.
        Task { [weak self] in
            guard let self else { return }
            if let mods = try? await self.garageService.fetchModifications(carIDs: cars.map(\.id)) {
                self.modifications = Dictionary(grouping: mods, by: \.carID)
            }
        }
    }

    /// Appear/tab-switch entry point (called by `SpottedCarsSection` via
    /// `GarageView`'s Spotted tab `.onAppear`) — the Spotted grid is no
    /// longer fetched as part of `loadOwnGarage()`'s launch-time load, so
    /// this is what actually populates it the first time the tab is opened.
    /// Only meaningful for the signed-in user's own garage: the other-user
    /// profile-preview path (`loadOtherGarage`) already fetches its spots
    /// eagerly as a one-off, uncached view, so there's nothing lazy to do
    /// there. Same cooldown-skip pattern as `loadIfStale()`, just scoped to
    /// this tab's own fetch instead of the whole-screen load.
    func loadSpottedCarsIfNeeded() async {
        guard isCurrentUser else { return }
        if !hasHydratedSpotsFromCache {
            hasHydratedSpotsFromCache = true
            await hydrateSpotsFromCache()
        }
        let withinCooldown = spotsLastFetchTime.map { Date().timeIntervalSince($0) < Self.appearRefreshCooldown } ?? false
        guard !withinCooldown else { return }
        await loadSpottedCars()
    }

    /// Fetches the first page of the signed-in user's own spots plus their
    /// like/comment state, and caches the result — the actual network half
    /// of `loadSpottedCarsIfNeeded()`.
    private func loadSpottedCars() async {
        guard let userID = try? await supabase.auth.session.user.id else { return }
        // Stamped up front, same reasoning as `lastFetchTime` in `performLoad`.
        spotsLastFetchTime = Date()
        do {
            let fetchedSpots = try await garageService.fetchSpots(page: 0)
            try Task.checkCancellation()
            spots = fetchedSpots
            nextSpotsPage = 1
            hasMorePages = fetchedSpots.count == GarageService.spotsPageSize

            // Best-effort, same reasoning as modifications in
            // `loadOwnGarage()` — a hiccup here should just leave like
            // badges at "0, not liked" rather than blocking the grid itself.
            if let summaries = try? await spotLikeService.fetchLikeSummaries(spotIDs: fetchedSpots.map(\.id)) {
                likeSummaries = summaries
            }
            await loadCommentData(for: fetchedSpots)

            GarageSpotsSnapshot(
                spots: spots,
                likeSummaries: likeSummaries,
                activityIDsBySpot: activityIDsBySpot,
                commentCounts: commentCounts
            ).save(userID: userID)
            preheatSpotImages()
        } catch is CancellationError {
            // Superseded by a newer load — expected, not a user-facing failure.
        } catch {
            loadErrorMessage = error.localizedDescription
        }
    }

    /// Pull-to-refresh entry point for the Spotted tab (`SpottedCarsSection`'s
    /// `.refreshable`) — always reloads, ignoring `loadSpottedCarsIfNeeded()`'s
    /// cooldown, same as `load()` does for the Cars/Dream tabs. Falls back to
    /// the full `load()` for the other-user profile-preview path, which has
    /// no separate lazy spots fetch of its own — `loadOtherGarage()` always
    /// loads everything together.
    func refreshSpottedCars() async {
        if isCurrentUser {
            await loadSpottedCars()
        } else {
            await load()
        }
    }

    /// Loads `userID`'s garage for the unified profile-preview screen. Cars/
    /// spots/friends/modifications/likes are only fetched when the viewer
    /// has full access (own profile, public stats, or an accepted
    /// friendship) — when the target is private and the viewer isn't a
    /// friend, the UI hides the 3-tab view entirely, so there's nothing to
    /// show and no reason to fetch it.
    private func loadOtherGarage(userID: UUID) async throws {
        async let profileTask = userService.fetchProfile(id: userID)
        async let statsPrivateTask = userService.fetchStatsPrivacy(id: userID)
        async let isFriendsTask = friendService.areFriends(with: userID)
        async let friendshipIDTask = friendService.friendshipID(with: userID)
        // Fetched regardless of privacy/friend access — sending (or having
        // already sent) a friend request doesn't depend on being able to
        // view the target's garage.
        async let pendingTask = friendService.hasPendingRequest(to: userID)

        let (profile, statsPrivate, friends, friendshipID, pending) = try await (
            profileTask, statsPrivateTask, isFriendsTask, friendshipIDTask, pendingTask
        )
        try Task.checkCancellation()
        self.profile = profile
        self.isPrivate = statsPrivate
        self.isFriends = friends
        self.activeFriendshipID = friendshipID
        self.hasPendingFriendRequest = pending
        loadErrorMessage = nil

        let hasFullAccess = !statsPrivate || friends
        guard hasFullAccess else {
            ownedCars = []
            dreamCars = []
            spots = []
            spotsCount = 0
            friendsCount = 0
            modifications = [:]
            likeSummaries = [:]
            activityIDsBySpot = [:]
            commentCounts = [:]
            hasMorePages = false
            return
        }

        async let carsTask = garageService.fetchCars(ownerID: userID)
        async let spotsTask = garageService.fetchSpots(spotterID: userID, page: 0)
        async let spotsCountTask = garageService.fetchSpotsCount(spotterID: userID)
        async let friendsCountTask = friendService.fetchFriends(userID: userID).count
        // Best-effort: a hiccup here should never block loading the
        // garage itself, just leave cards on the neutral placeholder icon.
        async let silhouettesTask = (try? await carDefinitionService.fetchSilhouetteLookup()) ?? []

        let (cars, spots, spotsCount, friendsCount, silhouettes) = try await (
            carsTask, spotsTask, spotsCountTask, friendsCountTask, silhouettesTask
        )
        try Task.checkCancellation()
        self.ownedCars = cars.filter { $0.carType == .owned }
        self.dreamCars = cars.filter { $0.carType == .dream }
        self.spots = spots
        self.spotsCount = spotsCount
        self.friendsCount = friendsCount
        nextSpotsPage = 1
        hasMorePages = spots.count == GarageService.spotsPageSize
        applySilhouettes(silhouettes)

        if let mods = try? await garageService.fetchModifications(carIDs: cars.map(\.id)) {
            modifications = Dictionary(grouping: mods, by: \.carID)
        }
        if let summaries = try? await spotLikeService.fetchLikeSummaries(spotIDs: spots.map(\.id)) {
            likeSummaries = summaries
        }
        await loadCommentData(for: spots)
    }

    /// Fetches the next page (`GarageService.spotsPageSize` rows) and
    /// appends it — called when the Spotted grid's trailing row/footer
    /// appears, same pattern as `NotificationCenterViewModel.loadMoreNotifications()`.
    /// Merges (rather than replaces) `likeSummaries`/`activityIDsBySpot`/
    /// `commentCounts` for the newly appended spots so already-loaded spots
    /// keep their state.
    func loadMoreSpots() async {
        // Bail if: no more pages, a page fetch is already in flight, the
        // initial load hasn't finished (would race page 0), or pagination
        // hasn't been seeded yet (`nextSpotsPage == 0` means `load()` never ran).
        guard hasMorePages, !isLoadingMore, !isLoading, nextSpotsPage > 0 else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let newSpots: [Spot]
            if isCurrentUser {
                newSpots = try await garageService.fetchSpots(page: nextSpotsPage)
            } else if let targetUserID {
                newSpots = try await garageService.fetchSpots(spotterID: targetUserID, page: nextSpotsPage)
            } else {
                return
            }
            spots.append(contentsOf: newSpots)
            nextSpotsPage += 1
            hasMorePages = newSpots.count == GarageService.spotsPageSize

            // Best-effort, same reasoning as the initial load — a hiccup
            // here just leaves the newly appended spots at an untouched
            // 0/unliked, 0-comment state until the next full reload.
            if let newLikes = try? await spotLikeService.fetchLikeSummaries(spotIDs: newSpots.map(\.id)) {
                for (key, value) in newLikes { likeSummaries[key] = value }
            }
            if let newActivityIDs = try? await activityService.fetchActivityIDs(forSpotIDs: newSpots.map(\.id)) {
                for (key, value) in newActivityIDs { activityIDsBySpot[key] = value }
                if let newCounts = try? await commentService.fetchCommentCounts(activityIDs: Array(newActivityIDs.values)) {
                    for (key, value) in newCounts { commentCounts[key] = value }
                }
            }
        } catch {
            loadErrorMessage = error.localizedDescription
        }
    }

    /// Best-effort, same reasoning as the like-summary fetches above — a
    /// hiccup here should just leave `activityIDsBySpot`/`commentCounts`
    /// empty (Detail Mode's comment thread falls back to the spot's own id,
    /// see `spotActivity(for:)`, and shows 0 until the next load) rather
    /// than blocking the rest of the garage from loading.
    private func loadCommentData(for spots: [Spot]) async {
        guard let ids = try? await activityService.fetchActivityIDs(forSpotIDs: spots.map(\.id)) else { return }
        activityIDsBySpot = ids
        commentCounts = (try? await commentService.fetchCommentCounts(activityIDs: Array(ids.values))) ?? [:]
    }

    private func applySilhouettes(_ silhouettes: [CarDefinitionService.SilhouetteLookupRow]) {
        silhouetteByMakeModel = Dictionary(
            silhouettes.compactMap { row -> (String, String)? in
                guard let silhouetteType = row.silhouetteType, !silhouetteType.isEmpty else { return nil }
                return ("\(row.make.lowercased())|\(row.model.lowercased())", silhouetteType)
            },
            uniquingKeysWith: { first, _ in first }
        )
    }

    /// Re-fetches only modification data (called after the detail sheet dismisses).
    func loadModifications() async {
        let allCars = ownedCars + dreamCars
        guard !allCars.isEmpty else { return }
        if let mods = try? await garageService.fetchModifications(carIDs: allCars.map(\.id)) {
            modifications = Dictionary(grouping: mods, by: \.carID)
        }
    }

    // MARK: - Mutations
    //
    // The editor sheet writes to Supabase itself (via GarageService) and
    // hands back the saved row — these just fold that result into local
    // state so the UI updates without a full re-fetch.

    func upsertCar(_ car: GarageCar) {
        switch car.carType {
        case .owned:
            if let index = ownedCars.firstIndex(where: { $0.id == car.id }) {
                ownedCars[index] = car
            } else if ownedCars.isEmpty {
                // Daily driver status is positional (index 0) — only claim
                // it when there's no existing daily driver to bump.
                ownedCars.insert(car, at: 0)
            } else {
                ownedCars.append(car)
            }
            dreamCars.removeAll { $0.id == car.id }
        case .dream:
            if let index = dreamCars.firstIndex(where: { $0.id == car.id }) {
                dreamCars[index] = car
            } else if dreamCars.isEmpty {
                // "The big one" hero status is positional (index 0) — only
                // claim it when there's no existing dream hero to bump.
                dreamCars.insert(car, at: 0)
            } else {
                dreamCars.append(car)
            }
            ownedCars.removeAll { $0.id == car.id }
        }
    }

    func delete(_ car: GarageCar) async {
        do {
            try await garageService.deleteCar(id: car.id)
            ownedCars.removeAll { $0.id == car.id }
            dreamCars.removeAll { $0.id == car.id }
            if profile?.dailyDriverCarID == car.id {
                // The Garage UI no longer reads `daily_driver_car_id` at all
                // (hero status is purely positional — see `CarCarouselSection`),
                // but the column still exists and could be read elsewhere, so
                // clear it as hygiene rather than leave it dangling at a
                // deleted car's UUID. Best-effort: the car is already gone
                // regardless of whether this call succeeds.
                try? await garageService.setDailyDriver(carID: nil)
                profile?.dailyDriverCarID = nil
            }
            actionErrorMessage = nil
        } catch {
            actionErrorMessage = error.localizedDescription
        }
    }

    // MARK: - Reorder

    /// Applies the reordered owned-car array from the section's working copy
    /// into the published `ownedCars`, making the new index-0 car the hero
    /// immediately. Dream cars are untouched.
    func applyReorder(_ reordered: [GarageCar]) {
        ownedCars = reordered
    }

    /// Writes the current `ownedCars` order to Supabase as sort_order values.
    /// On failure, re-fetches from the server to restore a consistent state.
    func saveReorder() async {
        let orderedIDs = ownedCars.map(\.id)
        do {
            try await garageService.updateSortOrder(orderedIDs: orderedIDs)
            actionErrorMessage = nil
        } catch {
            actionErrorMessage = "Couldn't save order: \(error.localizedDescription)"
            if let cars = try? await garageService.fetchCars() {
                ownedCars = cars.filter { $0.carType == .owned }
                dreamCars = cars.filter { $0.carType == .dream }
            }
        }
    }

    func applyDreamReorder(_ reordered: [GarageCar]) {
        dreamCars = reordered
    }

    func saveDreamReorder() async {
        let orderedIDs = dreamCars.map(\.id)
        do {
            try await garageService.updateSortOrder(orderedIDs: orderedIDs)
            actionErrorMessage = nil
        } catch {
            actionErrorMessage = "Couldn't save order: \(error.localizedDescription)"
            if let cars = try? await garageService.fetchCars() {
                ownedCars = cars.filter { $0.carType == .owned }
                dreamCars = cars.filter { $0.carType == .dream }
            }
        }
    }

    /// Keeps the Garage stats row's friend count in sync when a friend is
    /// removed from the stats modal (which owns its own friends list), so the
    /// count doesn't stay stale until the next full `load()`.
    func decrementFriendsCount() {
        friendsCount = max(0, friendsCount - 1)
    }

    /// Sends a friend request to the profile being viewed — only meaningful
    /// when `!isCurrentUser`. Optimistic, matching `RequestsViewModel
    /// .sendRequest`'s pattern: flips `hasPendingFriendRequest` immediately
    /// (the button reads it directly), reverting on failure.
    func sendFriendRequest() async {
        guard let targetUserID, !hasPendingFriendRequest else { return }
        hasPendingFriendRequest = true
        do {
            try await friendService.sendFriendRequest(to: targetUserID)
            actionErrorMessage = nil
        } catch {
            hasPendingFriendRequest = false
            actionErrorMessage = error.localizedDescription
        }
    }

    /// Removes the accepted friendship with the profile being viewed.
    /// Optimistic: clears `isFriends`/`activeFriendshipID` immediately and
    /// reverts on failure.
    func removeFriend() async {
        guard let friendshipID = activeFriendshipID else { return }
        isFriends = false
        activeFriendshipID = nil
        friendsCount = max(0, friendsCount - 1)
        do {
            try await friendService.removeFriendship(friendshipID: friendshipID)
            actionErrorMessage = nil
        } catch {
            isFriends = true
            activeFriendshipID = friendshipID
            friendsCount += 1
            actionErrorMessage = error.localizedDescription
        }
    }

    /// Optimistically flips like state for `spot`, then confirms against
    /// Supabase — reverting on failure (e.g. the friendship backing access
    /// was removed mid-session and RLS now rejects it).
    func toggleLike(_ spot: Spot) async {
        let previous = likeSummaries[spot.id] ?? SpotLikeSummary(count: 0, likedByMe: false)
        let wasLiked = previous.likedByMe
        likeSummaries[spot.id] = SpotLikeSummary(
            count: previous.count + (wasLiked ? -1 : 1),
            likedByMe: !wasLiked
        )
        do {
            if wasLiked {
                try await spotLikeService.unlike(spotID: spot.id)
            } else {
                try await spotLikeService.like(spotID: spot.id)
            }
            actionErrorMessage = nil
        } catch {
            likeSummaries[spot.id] = previous
            actionErrorMessage = error.localizedDescription
        }
    }

    // MARK: - Spot detail (ActivityCarSpotCard Detail Mode)

    /// Builds the `SpotActivity` `ActivityCarSpotCard`'s Detail Mode needs
    /// for one of this garage's spots. Every spot here belongs to
    /// `profile` — unlike Home/Map, which join `activities` → `profiles`
    /// per row, Garage only ever shows one owner's spots, so the actor
    /// fields are `profile`'s, not per-spot data.
    func spotActivity(for spot: Spot) -> SpotActivity {
        SpotActivity(
            id: activityIDsBySpot[spot.id] ?? spot.id,
            spot: spot,
            actorID: spot.spotterID,
            personName: profile?.displayName ?? profile?.username ?? "Driver",
            avatarURL: profile?.avatarURL,
            timeAgo: spot.spottedAt.garageRelativeLabel()
        )
    }

    /// Called by `InlineCommentsSection` (via `ActivityCarSpotCard`)
    /// whenever a spot's comment thread changes — same purpose as
    /// `HomeViewModel.setCommentCount`.
    func setCommentCount(activityID: UUID, count: Int) {
        commentCounts[activityID] = count
    }
}

// MARK: - Date helper (local)

private extension Date {
    func garageRelativeLabel() -> String {
        let s = -timeIntervalSinceNow
        if s < 60     { return "Just now" }
        if s < 3600   { return "\(Int(s / 60))m ago" }
        if s < 86400  { return "\(Int(s / 3600))h ago" }
        if s < 172800 { return "Yesterday" }
        return "\(Int(s / 86400))d ago"
    }
}
