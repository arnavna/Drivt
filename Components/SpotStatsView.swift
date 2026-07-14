import SwiftUI

/// Rarity/introduced-year/top-speed line(s) for a spotted car — shared by
/// the Home feed card, the Crew map callout, and Garage's spot detail, so
/// all three read identically. Renders nothing at all unless the spot has
/// a real catalog match with both a production year and a top speed —
/// an unmatched spot (no `car_definition_id`) or one matched only to the
/// generic body-style-only placeholder has nothing real to show here, and
/// showing a partial line (e.g. rarity with no speed) would look broken
/// rather than just absent.
struct SpotStatsView: View {
    let rarityTier: RarityTier?
    let productionStartYear: Int?
    let topSpeedMph: Int?
    /// `.inline`: one wrapping "Rarity: X · Introduced: Y · Top Speed: Z"
    /// line, used when the spot already has its own caption/note taking
    /// up room on the card. `.stacked`: the same three facts as separate,
    /// slightly larger lines, used when there's no caption competing for
    /// space.
    var layout: Layout
    /// Caller-supplied rather than hardcoded to `AppColor` — Garage's
    /// `GAC.textMuted`/`GAC.textFaint` are intentionally brighter than
    /// `AppColor`'s (see `GarageTheme.swift`), so a fixed color here would
    /// read too dim against Garage's own surrounding text. Defaults match
    /// `AppColor`, which is what Home/Map already use.
    var labelColor: Color = AppColor.textFaint
    var valueColor: Color = AppColor.textMuted
    /// Font for `.stacked` mode only — callers placing the stacked block
    /// next to a fixed-height thumbnail (e.g. the Home feed row when there's
    /// no caption to fill that space instead) can size it up to better match
    /// the thumbnail's height. `.inline` always uses `.caption` regardless.
    var stackedFont: Font = .subheadline

    enum Layout {
        case inline
        case stacked
    }

    var body: some View {
        if let rarityTier, let productionStartYear, let topSpeedMph {
            switch layout {
            case .inline:
                inlineLine(tier: rarityTier, year: productionStartYear, speed: topSpeedMph)
            case .stacked:
                stackedLines(tier: rarityTier, year: productionStartYear, speed: topSpeedMph)
            }
        }
    }

    private func inlineLine(tier: RarityTier, year: Int, speed: Int) -> some View {
        (
            Text("Rarity: ").foregroundColor(labelColor)
            + Text(tier.displayName).foregroundColor(tier.badgeColor).fontWeight(.semibold)
            + Text("  ·  Introduced: ").foregroundColor(labelColor)
            + Text(String(year)).foregroundColor(valueColor)
            + Text("  ·  Top Speed: ").foregroundColor(labelColor)
            + Text("\(speed) MPH").foregroundColor(valueColor)
        )
        .font(.caption)
        .lineLimit(2)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func stackedLines(tier: RarityTier, year: Int, speed: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Rarity: ").foregroundColor(labelColor)
                + Text(tier.displayName).foregroundColor(tier.badgeColor).fontWeight(.semibold)
            Text("Introduced: ").foregroundColor(labelColor)
                + Text(String(year)).foregroundColor(valueColor)
            Text("Top Speed: ").foregroundColor(labelColor)
                + Text("\(speed) MPH").foregroundColor(valueColor)
        }
        .font(stackedFont)
    }
}

#Preview {
    VStack(alignment: .leading, spacing: 20) {
        SpotStatsView(rarityTier: .common, productionStartYear: 1988, topSpeedMph: 125, layout: .inline)
        SpotStatsView(rarityTier: .ultraRare, productionStartYear: 2013, topSpeedMph: 217, layout: .stacked)
        SpotStatsView(rarityTier: nil, productionStartYear: nil, topSpeedMph: nil, layout: .inline)
    }
    .padding(16)
    .background(AppColor.background)
}
