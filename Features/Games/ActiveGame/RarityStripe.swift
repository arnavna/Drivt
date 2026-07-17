import SwiftUI

/// Thin left-edge accent stripe keyed to a spot's rarity tier — the
/// primary visual cue for rarity on the active-game recent-spots feed and
/// the Game Spots collection page (the tier text badge/section header
/// stays as secondary confirmation). Rare-tier-and-above gets a slow,
/// low-opacity breathing glow; common/uncommon/enthusiast stay fully
/// static — this is the page's 3rd and final ambient animation slot,
/// after the LIVE dot and the countdown ring, using the same slow-pulse
/// timing family as both.
struct RarityStripe: View {
    let tier: RarityTier?
    var width: CGFloat = 3

    @State private var glowOpacity: Double = 1.0

    private var color: Color { tier?.badgeColor ?? GC.border }
    private var isHighRarity: Bool { (tier ?? .common) >= .rare }

    var body: some View {
        RoundedRectangle(cornerRadius: width / 2)
            .fill(color)
            .frame(width: width)
            .frame(maxHeight: .infinity)
            .opacity(isHighRarity ? glowOpacity : 1)
            .onAppear {
                guard isHighRarity else { return }
                withAnimation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true)) {
                    glowOpacity = 0.45
                }
            }
    }
}
