import SwiftUI

struct SpottedCarCell: View {
    let car: SpottedCarEntry
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 0) {
                // Silhouette area
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(GAC.surface)

                    Car2DSilhouette(type: car.silhouette, tint: GAC.textFaint)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                }
                .frame(height: 76)

                // Info
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(car.make) \(car.model)")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(GAC.textMain)
                        .lineLimit(1)

                    Text(car.location)
                        .font(.caption2)
                        .foregroundColor(GAC.textFaint)
                        .lineLimit(1)

                    Text(car.rarity.label)
                        .font(.caption2.weight(.medium))
                        .foregroundColor(car.rarity.color)
                        .padding(.top, 2)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
            .background(GAC.raised)
            .cornerRadius(10)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(GAC.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
        ForEach(GarageMockData.spottedCars) { car in
            SpottedCarCell(car: car, onTap: {})
        }
    }
    .padding(16)
    .background(GAC.bg)
}
