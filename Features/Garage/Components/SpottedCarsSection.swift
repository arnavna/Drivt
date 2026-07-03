import SwiftUI

struct SpottedCarsSection: View {
    let spots: [Spot]

    @State private var selectedSpot: Spot?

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

            if spots.isEmpty {
                emptyState
            } else {
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(spots) { spot in
                        SpottedCarCell(spot: spot) {
                            selectedSpot = spot
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
        .sheet(item: $selectedSpot) { spot in
            CarDetailView(spot: spot)
        }
    }

    private var emptyState: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("No cars spotted yet")
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(GAC.textMain)
                Text("Head to Camera to spot your first car.")
                    .font(.caption)
                    .foregroundColor(GAC.textFaint)
            }
            Spacer()
        }
        .padding(14)
        .background(GAC.raised)
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(GAC.border, lineWidth: 1))
        .padding(.horizontal, 16)
    }
}

#Preview {
    ScrollView {
        SpottedCarsSection(spots: [])
    }
    .background(GAC.bg)
}
