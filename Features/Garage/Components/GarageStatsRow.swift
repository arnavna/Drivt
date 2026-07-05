import SwiftUI

struct GarageStatsRow: View {
    let spotted: Int
    let cars: Int
    let friends: Int
    let onTapStat: (GarageStatsTab) -> Void

    var body: some View {
        HStack(spacing: 0) {
            statCell(value: "\(spotted)", label: "Spotted") { onTapStat(.spotted) }
            divider
            statCell(value: "\(cars)", label: "Cars") { onTapStat(.owned) }
            divider
            statCell(value: "\(friends)", label: "Friends") { onTapStat(.friends) }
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

    private func statCell(value: String, label: String, onTap: @escaping () -> Void) -> some View {
        Button(action: onTap) {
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
        .buttonStyle(.plain)
    }
}

#Preview {
    GarageStatsRow(spotted: 142, cars: 3, friends: 18, onTapStat: { _ in })
        .padding(16)
        .background(GAC.bg)
}
