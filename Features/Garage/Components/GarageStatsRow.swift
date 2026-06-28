import SwiftUI

struct GarageStatsRow: View {
    let stats: GarageStats

    var body: some View {
        HStack(spacing: 0) {
            statCell(value: "\(stats.spotted)", label: "Spotted")
            divider
            statCell(value: "\(stats.cars)", label: "Cars")
            divider
            statCell(value: "\(stats.friends)", label: "Friends")
        }
        .padding(.vertical, 12)
        .background(GAC.raised)
        .cornerRadius(10)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(GAC.border, lineWidth: 1))
    }

    private var divider: some View {
        Rectangle()
            .fill(GAC.border)
            .frame(width: 1, height: 28)
    }

    private func statCell(value: String, label: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(GAC.textMain)
            Text(label)
                .font(.caption2.weight(.medium))
                .foregroundColor(GAC.textFaint)
        }
        .frame(maxWidth: .infinity)
    }
}

#Preview {
    GarageStatsRow(stats: GarageMockData.stats)
        .padding(16)
        .background(GAC.bg)
}
