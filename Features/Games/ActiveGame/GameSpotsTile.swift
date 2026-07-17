import SwiftUI

/// The "Game Spots" entry tile — gateway to the full collection view.
/// Reads as a distinct destination rather than another leaderboard-style
/// row: fanned silhouette chips (hand-of-cards treatment) instead of a
/// single icon glyph, and the claimed-car count rendered as a real stat
/// (dominant number + secondary label underneath) instead of small
/// caption text. Fully static otherwise — no ambient animation on the
/// chips/chevron — only a one-off press scale-down, a one-time count-up
/// on first appearance, and a looping shine sweep across the stat number
/// itself (see `ShineEffect`) to read as more tappable.
struct GameSpotsTile: View {
    let game: Game
    let qualifyingSpotCount: Int

    var body: some View {
        NavigationLink {
            MySpotsView(gameID: game.id)
        } label: {
            HStack(spacing: 16) {
                fannedChips

                VStack(alignment: .leading, spacing: 2) {
                    CountUpNumberText(
                        value: qualifyingSpotCount,
                        font: .system(size: 28, weight: .bold),
                        color: GC.textMain,
                        once: true
                    )
                    .shineEffect()
                    Text("cars claimed")
                        .font(.caption.weight(.medium))
                        .foregroundColor(GC.textMuted)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(GC.textFaint)
            }
            .padding(16)
            .background(GC.bg)
            .cornerRadius(14)
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(GC.orange.opacity(0.3), lineWidth: 1))
        }
        .buttonStyle(PressScaleButtonStyle())
    }

    /// Three small rounded-square chips fanned like a hand of playing
    /// cards — sedan centered and frontmost (full opacity), the supercar
    /// and SUV behind it on either side (dimmer), each rotated a few
    /// degrees off-axis. Real project silhouette assets (Assets.xcassets),
    /// not hand-drawn shapes — same `.renderingMode(.template)` tinting
    /// approach `CarSilhouetteView` uses for Garage.
    private var fannedChips: some View {
        ZStack {
            chip("supercar_exotic", rotation: -8, offsetX: -11, dimmed: true)
            chip("midsize_suv", rotation: 8, offsetX: 11, dimmed: true)
            chip("midsize_sedan", rotation: 0, offsetX: 0, dimmed: false)
        }
        .frame(width: 62, height: 40)
    }

    private func chip(_ assetName: String, rotation: Double, offsetX: CGFloat, dimmed: Bool) -> some View {
        RoundedRectangle(cornerRadius: 7)
            .fill(GC.bg)
            .frame(width: 30, height: 30)
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(GC.orange.opacity(0.3), lineWidth: 1))
            .overlay(
                Image(assetName)
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(dimmed ? GC.textFaint.opacity(0.6) : GC.textMain)
                    .padding(6)
            )
            .rotationEffect(.degrees(rotation))
            .offset(x: offsetX)
            .opacity(dimmed ? 0.7 : 1)
            .zIndex(dimmed ? 0 : 1)
    }
}

/// One-off press feedback (scale down while held, spring back on release)
/// — deliberately not a `repeatForever`/ambient effect, matching the
/// tile's "zero ambient animation" spec.
private struct PressScaleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

/// A diagonal highlight band that sweeps left-to-right across a view every
/// ~1.5s, masked to the view's own shape/pixels — the classic "shimmer
/// text" recipe: an overlay gradient, masked by a second copy of the same
/// content so the highlight only shows where the content itself is opaque.
private struct ShineEffect: ViewModifier {
    @State private var phase: CGFloat = -1.5

    func body(content: Content) -> some View {
        content
            .overlay(
                GeometryReader { geo in
                    LinearGradient(
                        colors: [.clear, Color.white.opacity(0.6), .clear],
                        startPoint: .leading, endPoint: .trailing
                    )
                    .frame(width: geo.size.width * 0.6)
                    .offset(x: geo.size.width * phase)
                }
                .mask(content)
            )
            .onAppear {
                withAnimation(.linear(duration: 1.5).repeatForever(autoreverses: false)) {
                    phase = 2
                }
            }
    }
}

private extension View {
    func shineEffect() -> some View { modifier(ShineEffect()) }
}

#Preview {
    GameSpotsTile(
        game: Game(
            id: UUID(), creatorID: UUID(), title: "Spot Race", gameType: .spotRace,
            winCondition: .mostPointsByEndTime, repeatPolicy: .perUser, status: .active,
            visibility: .private, startsAt: .now, createdAt: .now, updatedAt: .now
        ),
        qualifyingSpotCount: 14
    )
    .padding(16)
    .background(GC.bg)
}
