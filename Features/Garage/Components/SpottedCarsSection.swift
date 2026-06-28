import SwiftUI

struct SpottedCarsSection: View {
    let cars: [SpottedCarEntry]

    @State private var selectedCar: SpottedCarEntry?

    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Cars spotted")
                    .font(.subheadline.bold())
                    .foregroundColor(GAC.textMain)
                Text("Cars you've logged around town")
                    .font(.caption)
                    .foregroundColor(GAC.textFaint)
            }
            .padding(.horizontal, 16)

            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(cars) { car in
                    SpottedCarCell(car: car) {
                        selectedCar = car
                    }
                }
            }
            .padding(.horizontal, 16)
        }
        .sheet(item: $selectedCar) { car in
            CarDetailView(car: car)
        }
    }
}

#Preview {
    ScrollView {
        SpottedCarsSection(cars: GarageMockData.spottedCars)
    }
    .background(GAC.bg)
}
