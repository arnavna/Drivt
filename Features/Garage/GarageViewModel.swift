import Foundation
import Combine

@MainActor
final class GarageViewModel: ObservableObject {
    @Published private(set) var profile: Profile?
    @Published private(set) var ownedCars: [GarageCar] = []
    @Published private(set) var dreamCars: [GarageCar] = []
    @Published private(set) var spots: [Spot] = []
    @Published private(set) var friendsCount = 0
    /// Keyed by car ID — used for badge display on cards.
    @Published private(set) var modifications: [UUID: [CarModification]] = [:]

    @Published var isLoading = false
    @Published var loadErrorMessage: String?
    @Published var actionErrorMessage: String?

    private let garageService = GarageService()
    private let userService = UserService()

    /// The in-flight `load()` call, if any — cancelled before a new one
    /// starts so `.task` (on appear) and `.refreshable` (pull-to-refresh)
    /// racing each other can't interleave and overwrite state out of order.
    private var loadTask: Task<Void, Never>?

    var dailyDriverID: UUID? { profile?.dailyDriverCarID }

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

            let (profile, cars, spots, friendsCount) = try await (profileTask, carsTask, spotsTask, friendsTask)
            try Task.checkCancellation()
            self.profile = profile
            self.ownedCars = cars.filter { $0.carType == .owned }
            self.dreamCars = cars.filter { $0.carType == .dream }
            self.spots = spots
            self.friendsCount = friendsCount
            loadErrorMessage = nil

            if let mods = try? await garageService.fetchModifications(carIDs: cars.map(\.id)) {
                modifications = Dictionary(grouping: mods, by: \.carID)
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
            if dailyDriverID == car.id {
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

    func toggleDailyDriver(_ car: GarageCar) async {
        let newValue = (dailyDriverID == car.id) ? nil : car.id
        do {
            try await garageService.setDailyDriver(carID: newValue)
            profile?.dailyDriverCarID = newValue
            actionErrorMessage = nil
        } catch {
            actionErrorMessage = error.localizedDescription
        }
    }
}
