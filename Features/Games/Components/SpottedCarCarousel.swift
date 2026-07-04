import SwiftUI

struct SpottedCarCarousel: View {
    let car: SpottedCar
    let mediaCount: Int

    @State private var selectedIndex = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Image placeholder
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(GC.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(GC.border, lineWidth: 1)
                    )

                VStack(spacing: 8) {
                    Image(systemName: "car.fill")
                        .font(.system(size: 40))
                        .foregroundColor(GC.textFaint)
                    Text("\(car.year) \(car.make) \(car.model)")
                        .font(.caption.weight(.medium))
                        .foregroundColor(GC.textMuted)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 158)

            // Caption
            Text("\(car.spottedBy) spotted a \(car.make) \(car.model) \(car.location).")
                .font(.caption)
                .foregroundColor(GC.textMuted)
                .lineLimit(2)

            // Dot indicators
            HStack(spacing: 5) {
                ForEach(0..<mediaCount, id: \.self) { i in
                    Circle()
                        .fill(i == selectedIndex ? GC.orange : GC.border)
                        .frame(width: 5, height: 5)
                        .onTapGesture { selectedIndex = i }
                }
                Spacer()
            }
        }
    }
}

#Preview {
    SpottedCarCarousel(car: GamesMockData.activeGame.recentCar, mediaCount: 4)
        .padding(16)
        .background(GC.raised)
}
