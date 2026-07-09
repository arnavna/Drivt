import SwiftUI

/// High-contrast overlay pill for a hero card — "DAILY DRIVER" on the Cars
/// tab, "DREAM #1" on the Dream tab. Solid fill (not the low-opacity chip
/// used elsewhere in Garage) so it actually pops against the hero card's
/// gradient background, matching the design's emblem treatment.
struct GarageHeroBadge: View {
    let text: String
    var color: Color = GAC.blue

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 11, weight: .bold))
            .kerning(0.5)
            .foregroundColor(.white)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(color)
            .clipShape(Capsule())
            .shadow(color: color.opacity(0.55), radius: 6, y: 2)
    }
}

#Preview {
    VStack(spacing: 16) {
        GarageHeroBadge(text: "Daily driver", color: GAC.blue)
        GarageHeroBadge(text: "Dream #1", color: GAC.amber)
    }
    .padding(24)
    .background(GAC.raised)
}
