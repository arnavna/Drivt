import SwiftUI

struct CarCarouselSection: View {
    let cars: [GarageCar]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Your cars")
                .font(.subheadline.bold())
                .foregroundColor(GAC.textMain)
                .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(cars) { car in
                        GarageCarCard(car: car)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 4)
            }
        }
    }
}

#Preview {
    CarCarouselSection(cars: GarageMockData.myCars)
        .background(GAC.bg)
}
