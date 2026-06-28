import SwiftUI

struct DreamCarSection: View {
    let dreamCars: [DreamCar]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Dream car")
                .font(.subheadline.bold())
                .foregroundColor(GAC.textMain)
                .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(dreamCars) { car in
                        DreamCarCard(car: car)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 4)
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
        .frame(width: 220)
    }
}

#Preview {
    DreamCarSection(dreamCars: GarageMockData.dreamCars)
        .background(GAC.bg)
}
