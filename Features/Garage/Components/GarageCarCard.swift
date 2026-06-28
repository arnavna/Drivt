import SwiftUI

struct GarageCarCard: View {
    let car: GarageCar

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Car silhouette
            Car2DSilhouette(type: car.silhouette, tint: GAC.blue)
                .frame(height: 80)
                .padding(.vertical, 12)

            Divider().background(GAC.border)

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(car.year) \(car.make) \(car.model)")
                            .font(.subheadline.bold())
                            .foregroundColor(GAC.textMain)
                        Text(car.detail)
                            .font(.caption)
                            .foregroundColor(GAC.textMuted)
                    }
                    Spacer()
                    Text(car.tag)
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(GAC.orange)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(GAC.orange.opacity(0.12))
                        .cornerRadius(4)
                }
                .padding(.top, 12)

                Divider().background(GAC.border).padding(.top, 4)

                ExpandableModsSection(car: car)
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 10)
        }
        .background(GAC.raised)
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(GAC.border, lineWidth: 1))
        .frame(width: 260)
    }
}

#Preview {
    ScrollView(.horizontal) {
        HStack(spacing: 12) {
            ForEach(GarageMockData.myCars) { car in
                GarageCarCard(car: car)
            }
        }
        .padding(16)
    }
    .background(GAC.bg)
}
