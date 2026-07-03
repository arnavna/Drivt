import Foundation
import Combine

@MainActor
final class GarageViewModel: ObservableObject {
    @Published private(set) var profile: Profile?
    @Published private(set) var ownedCars: [GarageCar] = []
    @Published private(set) var dreamCars: [GarageCar] = []
    @Published private(set) var spots: [Spot] = []
    @Published private(set) var friendsCount = 0

    @Published var isLoading = false
    @Published var loadErrorMessage: String?
    @Published var actionErrorMessage: String?

    private let garageService = GarageService()
    private let userService = UserService()

    var dailyDriverID: UUID? { profile?.dailyDriverCarID }

    /// Loads profile, cars, spots, and friend count in parallel.
    func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            async let profileTask = userService.fetchProfile()
            async let carsTask = garageService.fetchCars()
            async let spotsTask = garageService.fetchSpots()
            async let friendsTask = garageService.fetchFriendsCount()

            let (profile, cars, spots, friendsCount) = try await (profileTask, carsTask, spotsTask, friendsTask)
            self.profile = profile
            self.ownedCars = cars.filter { $0.carType == .owned }
            self.dreamCars = cars.filter { $0.carType == .dream }
            self.spots = spots
            self.friendsCount = friendsCount
            loadErrorMessage = nil
        } catch {
            loadErrorMessage = error.localizedDescription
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
