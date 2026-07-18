import SwiftUI

/// A soft diagonal highlight band that sweeps left-to-right across a view
/// on a loop, masked to the view's own shape/pixels — the classic
/// "shimmer" recipe: an overlay gradient, masked by a second copy of the
/// same content so the highlight only shows where the content itself is
/// opaque. Shared by the Game Spots tile's "cars claimed" stat and the
/// leaderboard chart's selected player name.
struct ShineEffect: ViewModifier {
    var color: Color = .white
    var peakOpacity: Double = 0.45
    var duration: Double = 1.1

    @State private var phase: CGFloat = -1.5

    func body(content: Content) -> some View {
        content
            .overlay(
                GeometryReader { geo in
                    LinearGradient(
                        colors: [.clear, color.opacity(peakOpacity), .clear],
                        startPoint: .leading, endPoint: .trailing
                    )
                    .frame(width: geo.size.width * 0.6)
                    .offset(x: geo.size.width * phase)
                }
                .mask(content)
            )
            .onAppear {
                withAnimation(.linear(duration: duration).repeatForever(autoreverses: false)) {
                    phase = 2
                }
            }
    }
}

extension View {
    /// Soft, not-too-noticeable looping shine — see `ShineEffect`.
    func shineEffect(color: Color = .white, peakOpacity: Double = 0.45, duration: Double = 1.1) -> some View {
        modifier(ShineEffect(color: color, peakOpacity: peakOpacity, duration: duration))
    }
}
