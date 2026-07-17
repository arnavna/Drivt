import SwiftUI

/// The "Game Spots" entry tile — gateway to the full collection view.
/// Reads as a distinct destination rather than another leaderboard-style
/// row: fanned silhouette chips (hand-of-cards treatment) instead of a
/// single icon glyph, and the claimed-car count rendered as a real stat
/// (dominant number + secondary label underneath) instead of small
/// caption text. Fully static otherwise — no ambient animation — only a
/// one-off press scale-down and a one-time count-up on first appearance.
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
            .background(GC.raised)
            .cornerRadius(14)
            // Distinct muted/warm border, deliberately not `GC.orange` —
            // that's reserved for rank, and this tile shouldn't visually
            // compete with the podium for "most orange thing on the page."
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(GC.border, lineWidth: 1))
        }
        .buttonStyle(PressScaleButtonStyle())
    }

    /// Three small rounded-square chips fanned like a hand of playing
    /// cards — sedan centered and frontmost (full opacity), the supercar
    /// and SUV behind it on either side (dimmer), each rotated a few
    /// degrees off-axis. Same bounded-tile visual language (dark surface
    /// fill + thin border) as the rarity cards in the recent-spots feed.
    private var fannedChips: some View {
        ZStack {
            chip(.sportsCar, rotation: -8, offsetX: -11, dimmed: true)
            chip(.suv, rotation: 8, offsetX: 11, dimmed: true)
            chip(.sedan, rotation: 0, offsetX: 0, dimmed: false)
        }
        .frame(width: 62, height: 40)
    }

    private func chip(_ type: CarSilhouetteType, rotation: Double, offsetX: CGFloat, dimmed: Bool) -> some View {
        RoundedRectangle(cornerRadius: 7)
            .fill(GC.surface)
            .frame(width: 30, height: 30)
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(GC.border, lineWidth: 1))
            .overlay(
                Car2DSilhouette(type: type, tint: dimmed ? GC.textFaint.opacity(0.6) : GC.textMain)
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
