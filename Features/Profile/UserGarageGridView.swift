import SwiftUI

/// Read-only Instagram-style grid of another user's owned cars, reached
/// via "View Garage" on their profile preview. Deliberately not the
/// full self-scoped `GarageView`/`GarageCarDetailView` — those assume an
/// editable owner; this is just for browsing someone else's cars.
struct UserGarageGridView: View {
    let userID: UUID
    let displayName: String

    @State private var cars: [GarageCar] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

    private let garageService = GarageService()

    var body: some View {
        ZStack {
            AppColor.background.ignoresSafeArea()

            if isLoading {
                ProgressView().tint(AppColor.textFaint)
            } else if let errorMessage {
                Text(errorMessage)
                    .font(.subheadline)
                    .foregroundColor(AppColor.textMuted)
                    .padding(24)
            } else {
                CarGridView(
                    items: cars,
                    imageURL: { $0.imageURL },
                    silhouetteType: { .infer(make: $0.make, model: $0.model) },
                    onTap: { _ in },
                    emptyIcon: "car.side",
                    emptyTitle: "No cars yet",
                    emptySubtitle: "\(displayName)'s garage is empty"
                )
            }
        }
        .navigationTitle("\(displayName)'s Garage")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        await runCatchingCancellation {
            cars = try await garageService.fetchCars(ownerID: userID)
            errorMessage = nil
        } onError: { message in
            self.errorMessage = message
        }
    }
}

#Preview {
    NavigationStack {
        UserGarageGridView(userID: UUID(), displayName: "Jane")
    }
}
