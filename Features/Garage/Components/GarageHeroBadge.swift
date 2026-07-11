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
            .foregroundColor(color.accessibleTextColor)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(color)
            .clipShape(Capsule())
            .shadow(color: color.opacity(0.55), radius: 6, y: 2)
    }
}

extension Color {
    /// WCAG 2.1 relative luminance (0...1). See
    /// https://www.w3.org/TR/WCAG21/#dfn-relative-luminance — each sRGB
    /// channel is linearized before being weighted, since perceived
    /// brightness isn't linear in the raw 0...1 component values.
    var relativeLuminance: Double {
        let components = UIColor(self).cgColor.components ?? [0, 0, 0]
        // Grayscale colors (e.g. Color.white/.black) report a single
        // white/alpha pair rather than RGB — treat that value as all three
        // channels instead of crashing on an out-of-bounds index.
        let (r, g, b): (CGFloat, CGFloat, CGFloat) = components.count >= 3
            ? (components[0], components[1], components[2])
            : (components[0], components[0], components[0])

        func linearize(_ channel: CGFloat) -> Double {
            let c = Double(channel)
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }

        return 0.2126 * linearize(r) + 0.7152 * linearize(g) + 0.0722 * linearize(b)
    }

    /// WCAG 2.1 contrast ratio (1...21) between this color and `other`. See
    /// https://www.w3.org/TR/WCAG21/#dfn-contrast-ratio
    func contrastRatio(with other: Color) -> Double {
        let (l1, l2) = (relativeLuminance, other.relativeLuminance)
        return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }

    /// White by default, matching every other badge/text treatment in
    /// Garage — only drops to black when the background is light enough
    /// (Pearl White, Silver, near-white paints) that white text would
    /// actually fail readability. Deliberately not "whichever of black/white
    /// wins the contrast ratio" — that flips to black for mid-brightness
    /// colors too (yellow, light green), which reads as inconsistent
    /// against the rest of the app's white-text badges.
    var accessibleTextColor: Color {
        relativeLuminance > 0.7 ? .black : .white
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
