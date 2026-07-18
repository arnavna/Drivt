import SwiftUI

/// A rotating, glowing colored border — a crisp `AngularGradient` stroke
/// with a blurred, larger duplicate of the same stroke behind it for
/// ambient glow, both continuously rotating. Originally built for the
/// leaderboard chart's box (orange); also used to make the spot-
/// confirmation photo's rarity border read at the same vibrancy (tinted to
/// that spot's rarity color instead).
///
/// Applied via `.overlay(RotatingGlowBorder(...))`, not split
/// background/overlay — both stroke layers here are pure outlines (no
/// fill), so drawing the blurred one in front of already-opaque content
/// looks the same as drawing it behind: almost all of its visual footprint
/// already falls outside the shape's own edge either way.
struct RotatingGlowBorder: View {
    let color: Color
    var cornerRadius: CGFloat = 20
    /// Boosted briefly for a one-shot "celebration" moment — see callers
    /// (e.g. `GameLeaderboardView`'s Replay Game finish).
    var isPulsing: Bool = false
    var rotationDuration: Double = 6

    @State private var rotation: Double = 0

    private var gradient: AngularGradient {
        AngularGradient(
            colors: [
                color.opacity(0.2), color, color.opacity(0.2),
                color.opacity(0.6), color.opacity(0.2),
            ],
            center: .center,
            angle: .degrees(rotation)
        )
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius)
                .stroke(gradient, lineWidth: isPulsing ? 12 : 8)
                .blur(radius: 10)
                .opacity(isPulsing ? 0.9 : 0.55)
            RoundedRectangle(cornerRadius: cornerRadius)
                .stroke(gradient, lineWidth: isPulsing ? 2.5 : 1.5)
        }
        .onAppear {
            withAnimation(.linear(duration: rotationDuration).repeatForever(autoreverses: false)) {
                rotation = 360
            }
        }
    }
}

#Preview {
    RoundedRectangle(cornerRadius: 20)
        .fill(GC.bg)
        .frame(width: 200, height: 140)
        .overlay(RotatingGlowBorder(color: GC.orange))
        .padding(40)
        .background(GC.bg)
}
