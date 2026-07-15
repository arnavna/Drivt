import Foundation
import Combine
import Auth
import Supabase

@MainActor
final class GarageViewModel: ObservableObject {
    @Published private(set) var profile: Profile?
    @Published private(set) var ownedCars: [GarageCar] = []
    @Published private(set) var dreamCars: [GarageCar] = []
    /// Capped to `spotsGridLimit` most recent — see `spotsCount` for the
    /// true total (shown in the "Spotted" stat).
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

    @Published var isLoading = false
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

    /// How many spots the Spotted grid loads at once — enough for a couple
    /// screenfuls; older spots are still counted (`spotsCount`) but not
    /// fetched (with their image URLs) until there's paging UI to load them.
    private static let spotsGridLimit = 60

    /// The in-flight `load()` call, if any — cancelled before a new one
    /// starts so `.task` (on appear) and `.refreshable` (pull-to-refresh)
    /// racing each other can't interleave and overwrite state out of order.
    private var loadTask: Task<Void, Never>?

    init(targetUserID: UUID? = nil) {
        self.targetUserID = targetUserID
        self.isCurrentUser = targetUserID == nil
    }

    /// The catalog silhouette to render for this car, matched by
    /// make/model (case-insensitive) against `car_definitions` — `nil`
    /// when there's no match, which `CarSilhouetteView` renders as a
    /// neutral placeholder icon.
    func silhouetteType(for car: GarageCar) -> String? {
        silhouetteByMakeModel["\(car.make.lowercased())|\(car.model.lowercased())"]
    }

    /// Loads profile, cars, spots, and friend count in parallel, then
    /// fetches modifications for all cars (best-effort — badge display only).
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
        async let spotsTask = garageService.fetchSpots(limit: Self.spotsGridLimit)
        async let spotsCountTask = garageService.fetchSpotsCount(spotterID: userID)
        async let friendsTask = garageService.fetchFriendsCount()
        // Best-effort: a hiccup here should never block loading the
        // garage itself, just leave cards on the neutral placeholder icon.
        async let silhouettesTask = (try? await carDefinitionService.fetchSilhouetteLookup()) ?? []

        let (profile, cars, spots, spotsCount, friendsCount, silhouettes) = try await (
            profileTask, carsTask, spotsTask, spotsCountTask, friendsTask, silhouettesTask
        )
        try Task.checkCancellation()
        self.profile = profile
        self.ownedCars = cars.filter { $0.carType == .owned }
        self.dreamCars = cars.filter { $0.carType == .dream }
        self.spots = spots
        self.spotsCount = spotsCount
        self.friendsCount = friendsCount
        self.isPrivate = false
        self.isFriends = false
        self.hasPendingFriendRequest = false
        applySilhouettes(silhouettes)
        loadErrorMessage = nil

        if let mods = try? await garageService.fetchModifications(carIDs: cars.map(\.id)) {
            modifications = Dictionary(grouping: mods, by: \.carID)
        }
        // Best-effort, same reasoning as modifications above — a hiccup
        // here should just leave like badges at "0, not liked" rather
        // than blocking the rest of the garage from loading.
        if let summaries = try? await spotLikeService.fetchLikeSummaries(spotIDs: spots.map(\.id)) {
            likeSummaries = summaries
        }
        await loadCommentData(for: spots)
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
        // Fetched regardless of privacy/friend access — sending (or having
        // already sent) a friend request doesn't depend on being able to
        // view the target's garage.
        async let pendingTask = friendService.hasPendingRequest(to: userID)

        let (profile, statsPrivate, friends, pending) = try await (
            profileTask, statsPrivateTask, isFriendsTask, pendingTask
        )
        try Task.checkCancellation()
        self.profile = profile
        self.isPrivate = statsPrivate
        self.isFriends = friends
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
            return
        }

        async let carsTask = garageService.fetchCars(ownerID: userID)
        async let spotsTask = garageService.fetchSpots(spotterID: userID, limit: Self.spotsGridLimit)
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
        applySilhouettes(silhouettes)

        if let mods = try? await garageService.fetchModifications(carIDs: cars.map(\.id)) {
            modifications = Dictionary(grouping: mods, by: \.carID)
        }
        if let summaries = try? await spotLikeService.fetchLikeSummaries(spotIDs: spots.map(\.id)) {
            likeSummaries = summaries
        }
        await loadCommentData(for: spots)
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
