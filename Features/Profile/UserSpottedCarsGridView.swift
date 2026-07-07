import SwiftUI

/// Read-only Instagram-style grid of another user's spotted cars, reached
/// via the "Spotted" stat on their profile preview when their stats are
/// public. Mirrors `UserGarageGridView` — browsing only, no edit affordances.
struct UserSpottedCarsGridView: View {
    let userID: UUID
    let displayName: String

    @State private var spots: [Spot] = []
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
                    items: spots,
                    imageURL: { $0.imageURL },
                    silhouetteType: { .infer(make: $0.make, model: $0.model) },
                    onTap: { _ in },
                    emptyIcon: "camera.viewfinder",
                    emptyTitle: "No spots yet",
                    emptySubtitle: "\(displayName) hasn't spotted any cars yet"
                )
            }
        }
        .navigationTitle("\(displayName)'s Spots")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        await runCatchingCancellation {
            spots = try await garageService.fetchRecentSpots(spotterID: userID, limit: 500)
            errorMessage = nil
        } onError: { message in
            self.errorMessage = message
        }
    }
}

#Preview {
    NavigationStack {
        UserSpottedCarsGridView(userID: UUID(), displayName: "Jane")
    }
}
