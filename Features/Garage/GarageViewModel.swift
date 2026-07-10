import Foundation
import Combine

@MainActor
final class GarageViewModel: ObservableObject {
    @Published private(set) var profile: Profile?
    @Published private(set) var ownedCars: [GarageCar] = []
    @Published private(set) var dreamCars: [GarageCar] = []
    @Published private(set) var spots: [Spot] = []
    /// Keyed by spot ID — aggregated like count + "did I like this",
    /// see `SpotLikeService.fetchLikeSummaries`.
    @Published private(set) var likeSummaries: [UUID: SpotLikeSummary] = [:]
    @Published private(set) var friendsCount = 0
    /// Keyed by car ID — used for badge display on cards.
    @Published private(set) var modifications: [UUID: [CarModification]] = [:]
    /// Keyed by "lowercased(make)|lowercased(model)" — resolves an owned/
    /// dream `GarageCar` (which has no direct link to `car_definitions`)
    /// to its catalog silhouette. Missing entry means no match, same as a
    /// blank `silhouette_type` — both fall back to "fallback_car" (see
    /// `GarageCarSilhouetteView`), never an invented guess.
    private var silhouetteByMakeModel: [String: String] = [:]

    @Published var isLoading = false
    @Published var loadErrorMessage: String?
    @Published var actionErrorMessage: String?

    private let garageService = GarageService()
    private let userService = UserService()
    private let carDefinitionService = CarDefinitionService()
    private let spotLikeService = SpotLikeService()

    /// The in-flight `load()` call, if any — cancelled before a new one
    /// starts so `.task` (on appear) and `.refreshable` (pull-to-refresh)
    /// racing each other can't interleave and overwrite state out of order.
    private var loadTask: Task<Void, Never>?

    /// The catalog silhouette to render for this car, matched by
    /// make/model (case-insensitive) against `car_definitions` — `nil`
    /// when there's no match, which `GarageCarSilhouetteView` renders as
    /// the neutral "fallback_car" asset.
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
            async let profileTask = userService.fetchProfile()
            async let carsTask = garageService.fetchCars()
            async let spotsTask = garageService.fetchSpots()
            async let friendsTask = garageService.fetchFriendsCount()
            // Best-effort: a hiccup here should never block loading the
            // garage itself, just leave cards on the "fallback_car" image.
            async let silhouettesTask = (try? await carDefinitionService.fetchSilhouetteLookup()) ?? []

            let (profile, cars, spots, friendsCount, silhouettes) = try await (
                profileTask, carsTask, spotsTask, friendsTask, silhouettesTask
            )
            try Task.checkCancellation()
            self.profile = profile
            self.ownedCars = cars.filter { $0.carType == .owned }
            self.dreamCars = cars.filter { $0.carType == .dream }
            self.spots = spots
            self.friendsCount = friendsCount
            self.silhouetteByMakeModel = Dictionary(
                silhouettes.compactMap { row -> (String, String)? in
                    guard let silhouetteType = row.silhouetteType, !silhouetteType.isEmpty else { return nil }
                    return ("\(row.make.lowercased())|\(row.model.lowercased())", silhouetteType)
                },
                uniquingKeysWith: { first, _ in first }
            )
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
        } catch is CancellationError {
            // Superseded by a newer load() call, or the view disappeared
            // mid-fetch — expected, not a user-facing failure.
        } catch {
            loadErrorMessage = error.localizedDescription
        }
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
            } else {
                ownedCars.insert(car, at: 0)
            }
            dreamCars.removeAll { $0.id == car.id }
        case .dream:
            if let index = dreamCars.firstIndex(where: { $0.id == car.id }) {
                dreamCars[index] = car
            } else {
                dreamCars.insert(car, at: 0)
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

    /// Keeps the Garage stats row's friend count in sync when a friend is
    /// removed from the stats modal (which owns its own friends list), so the
    /// count doesn't stay stale until the next full `load()`.
    func decrementFriendsCount() {
        friendsCount = max(0, friendsCount - 1)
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

}
