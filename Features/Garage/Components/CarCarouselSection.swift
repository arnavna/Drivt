import SwiftUI

// A single fixed card frame — swiping pages through `cars` so only the
// silhouette/info inside the frame changes, rather than scrolling a
// row of separate cards.
struct CarCarouselSection: View {
    let cars: [GarageCar]

    @State private var selection = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Your cars")
                    .font(.subheadline.bold())
                    .foregroundColor(GAC.textMain)
                Spacer()
                if cars.count > 1 {
                    Text("\(selection + 1)/\(cars.count)")
                        .font(.caption2.weight(.medium))
                        .foregroundColor(GAC.textFaint)
                }
            }
            .padding(.horizontal, 16)

            TabView(selection: $selection) {
                ForEach(Array(cars.enumerated()), id: \.offset) { index, car in
                    GarageCarCard(car: car)
                        .padding(.horizontal, 16)
                        .tag(index)
                }
            }
            .frame(height: 400)
            .tabViewStyle(.page(indexDisplayMode: .never))

            if cars.count > 1 {
                CarouselPageDots(count: cars.count, selection: selection)
                    .padding(.horizontal, 16)
            }
        }
    }
}

#Preview {
    CarCarouselSection(cars: GarageMockData.myCars)
        .background(GAC.bg)
}
