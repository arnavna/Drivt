import SwiftUI

struct SpottedCarCell: View {
    let spot: Spot
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 0) {
                // Photo area — real uploaded (blurred) photo if present,
                // otherwise a silhouette placeholder.
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(GAC.surface)

                    if let urlString = spot.imageURL, let url = URL(string: urlString) {
                        AsyncImage(url: url) { image in
                            image.resizable().scaledToFill()
                        } placeholder: {
                            Car2DSilhouette(type: .infer(make: spot.make, model: spot.model), tint: GAC.textFaint)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    } else {
                        Car2DSilhouette(type: .infer(make: spot.make, model: spot.model), tint: GAC.textFaint)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                    }
                }
                .frame(height: 76)
                .clipped()

                // Info
                VStack(alignment: .leading, spacing: 3) {
                    Text(spot.displayTitle)
                        .font(.caption.weight(.semibold))
                        .foregroundColor(GAC.textMain)
                        .lineLimit(1)

                    Text(spot.displayLocation)
                        .font(.caption2)
                        .foregroundColor(GAC.textFaint)
                        .lineLimit(1)

                    Text(spot.spottedAt, style: .relative)
                        .font(.caption2.weight(.medium))
                        .foregroundColor(GAC.textFaint)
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
        SpottedCarCell(
            spot: Spot(
                id: UUID(), spotterID: UUID(), make: "Subaru", model: "Crosstrek", year: 2021,
                imageURL: nil, latitude: nil, longitude: nil,
                locationLabel: "Philadelphia, PA", note: nil, spottedAt: .now
            ),
            onTap: {}
        )
    }
    .padding(16)
    .background(GAC.bg)
}
