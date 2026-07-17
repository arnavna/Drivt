import SwiftUI

/// Thin circular "battery drain" gauge for a timed game's countdown — the
/// fraction of total game duration remaining, drawn as an arc from a full
/// ring at the start down to a sliver near the end. Orange normally; red
/// (`GC.red` — the same red the ghost Delete/Leave buttons use) with a
/// slow breathing pulse once under an hour remains. Stateless/driven by
/// `fraction`/`isUrgent` rather than owning its own clock, so the caller
/// (`ActiveGameView.countdownRow`) can compute both from the same
/// `TimelineView` tick as the adjacent "Ends in Xd Yh" text — otherwise the
/// two would drift out of sync on their own independent timers.
struct RingCountdownGauge: View {
    /// 0...1, fraction of the game's total duration still remaining.
    let fraction: Double
    let isUrgent: Bool
    var size: CGFloat = 24
    var lineWidth: CGFloat = 2.5

    /// Always oscillates from `onAppear` — cheap (just opacity) — and is
    /// only ever visible while `isUrgent`, rather than starting/stopping a
    /// `repeatForever` animation dynamically as urgency flips.
    @State private var pulseOpacity: Double = 1.0

    var body: some View {
        Circle()
            .trim(from: 0, to: max(min(fraction, 1), 0.02))
            .stroke(isUrgent ? GC.red : GC.orange, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
            .rotationEffect(.degrees(-90))
            .frame(width: size, height: size)
            .opacity(isUrgent ? pulseOpacity : 1)
            .onAppear {
                withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) {
                    pulseOpacity = 0.55
                }
            }
    }
}

#Preview {
    HStack(spacing: 20) {
        RingCountdownGauge(fraction: 0.82, isUrgent: false)
        RingCountdownGauge(fraction: 0.08, isUrgent: true)
    }
    .padding(24)
    .background(GC.bg)
}
