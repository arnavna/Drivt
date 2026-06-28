import SwiftUI

struct GarageView: View {
    var body: some View {
        ZStack {
            GAC.bg.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {

                    // Header title
                    HStack {
                        Text("Garage")
                            .font(.title2.bold())
                            .foregroundColor(GAC.textMain)
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 6)

                    // Profile
                    GarageProfileHeader(user: GarageMockData.user)
                        .padding(.horizontal, 16)

                    // Stats
                    GarageStatsRow(stats: GarageMockData.stats)
                        .padding(.horizontal, 16)

                    // Your cars
                    CarCarouselSection(cars: GarageMockData.myCars)

                    // Dream cars
                    DreamCarSection(dreamCars: GarageMockData.dreamCars)

                    // Spotted cars catalog
                    SpottedCarsSection(cars: GarageMockData.spottedCars)

                    Spacer(minLength: 40)
                }
                .padding(.vertical, 8)
            }
        }
    }
}

#Preview {
    GarageView()
}
