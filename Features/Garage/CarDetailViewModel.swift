import Foundation
import Combine

@MainActor
final class CarDetailViewModel: ObservableObject {
    @Published var modifications: [CarModification] = []
    @Published var isLoading = false
    @Published var errorMessage: String?

    let car: GarageCar
    private let service = GarageService()

    init(car: GarageCar) {
        self.car = car
    }

    func load() async {
        isLoading = true
        defer { isLoading = false }
        await runCatchingCancellation {
            modifications = try await service.fetchModifications(for: car.id)
            errorMessage = nil
        } onError: { message in
            self.errorMessage = message
        }
    }

    func add(type: ModificationType, notes: String?) async {
        do {
            let mod = try await service.addModification(
                carID: car.id,
                type: type,
                notes: notes?.nilIfEmpty
            )
            modifications.insert(mod, at: 0)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func remove(_ mod: CarModification) async {
        do {
            try await service.removeModification(id: mod.id)
            modifications.removeAll { $0.id == mod.id }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
