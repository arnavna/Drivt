import SwiftUI

// A single fixed card frame — swiping pages through `dreamCars` so only
// the silhouette/info inside the frame changes, rather than scrolling a
// row of separate cards.
struct DreamCarSection: View {
    let dreamCars: [DreamCar]

    @State private var selection = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Dream car")
                    .font(.subheadline.bold())
                    .foregroundColor(GAC.textMain)
                Spacer()
                if dreamCars.count > 1 {
                    Text("\(selection + 1)/\(dreamCars.count)")
                        .font(.caption2.weight(.medium))
                        .foregroundColor(GAC.textFaint)
                }
            }
            .padding(.horizontal, 16)

            TabView(selection: $selection) {
                ForEach(Array(dreamCars.enumerated()), id: \.offset) { index, car in
                    DreamCarCard(car: car)
                        .padding(.horizontal, 16)
                        .tag(index)
                }
            }
            .frame(height: 180)
            .tabViewStyle(.page(indexDisplayMode: .never))

            if dreamCars.count > 1 {
                CarouselPageDots(count: dreamCars.count, selection: selection)
                    .padding(.horizontal, 16)
            }
        }
    }
}

private struct DreamCarCard: View {
    let car: DreamCar

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Car2DSilhouette(type: car.silhouette, tint: GAC.amber)
                .frame(height: 70)
                .padding(.vertical, 10)

            Divider().background(GAC.border)

            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text("\(car.make) \(car.model)")
                        .font(.subheadline.bold())
                        .foregroundColor(GAC.textMain)
                    Spacer()
                    Text("Dream")
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(GAC.amber)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(GAC.amber.opacity(0.12))
                        .cornerRadius(4)
                }
                Text(car.note)
                    .font(.caption)
                    .foregroundColor(GAC.textMuted)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .background(GAC.raised)
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(GAC.border, lineWidth: 1))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

#Preview {
    DreamCarSection(dreamCars: GarageMockData.dreamCars)
        .background(GAC.bg)
}
