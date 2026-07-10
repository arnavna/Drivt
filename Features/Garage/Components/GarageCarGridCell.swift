import SwiftUI

/// Small 2-col grid card for the "Garage" (owned) and "Also chasing"
/// (dream) grids below each tab's hero card. Tap opens the full detail
/// sheet — unlike the hero card, there's no inline menu here; edit/delete
/// live in that detail sheet, matching the design's small grid tiles.
struct GarageCarGridCell: View {
    let car: GarageCar
    var silhouetteType: String? = nil
    var subtitle: String = ""
    let onTap: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // An explicit height (not left to size naturally) keeps every
            // grid row a consistent height regardless of a given car's
            // aspect ratio — a boxy off-road SUV and a low, long wagon
            // silhouette would otherwise each claim a different natural
            // height at the same width, making grid rows uneven.
            CarSilhouetteView(silhouetteType: silhouetteType)
                .frame(maxWidth: .infinity, height: 84)
                .padding(.vertical, 8)

            VStack(alignment: .leading, spacing: 3) {
                Text(car.displayTitle)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(GAC.textMain)
                    .lineLimit(1)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 12, weight: .regular))
                        .foregroundColor(GAC.textFaint)
                        .lineLimit(1)
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(GAC.raised)
        .cornerRadius(14)
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(GAC.border, lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 14))
        .onTapGesture(perform: onTap)
    }
}

#Preview {
    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
        GarageCarGridCell(
            car: GarageCar(
                id: UUID(), ownerID: UUID(), carType: .owned,
                make: "Mazda", model: "3", year: 2019, color: "Soul Red",
                nickname: nil, notes: nil, imageURL: nil, createdAt: .now
            ),
            subtitle: "Soul Red",
            onTap: {}
        )
    }
    .padding(16)
    .background(GAC.bg)
}
