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
    /// Nameplate's country of origin, from the catalog CSV — shown as a
    /// flag next to `productionStartYear`. Nullable/unmapped countries just
    /// omit the flag rather than showing a placeholder.
    var countryOfOrigin: String? = nil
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
            + Text(introducedValueText(year: year))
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
                + introducedValueText(year: year)
            Text("Top Speed: ").foregroundColor(labelColor)
                + Text("\(speed) MPH").foregroundColor(valueColor)
        }
        .font(stackedFont)
    }

    /// "1988" or "1988 | 🇯🇵" when the country maps to a known flag —
    /// `countryOfOrigin` is a free-text CSV column, so an unrecognized or
    /// missing value just omits the flag rather than showing a placeholder.
    private func introducedValueText(year: Int) -> Text {
        if let flag = countryOfOrigin.flatMap(CountryFlags.flag(for:)) {
            Text("\(String(year)) | \(flag)").foregroundColor(valueColor)
        } else {
            Text(String(year)).foregroundColor(valueColor)
        }
    }
}

/// Country-name -> flag-emoji lookup for `CarDefinition.countryOfOrigin`
/// (a free-text catalog CSV column, not an ISO code) — small, fixed set
/// matching the countries actually present in the catalog today. New
/// countries added to future catalog imports just won't show a flag until
/// added here (never crashes/shows a placeholder).
enum CountryFlags {
    private static let flagsByCountry: [String: String] = [
        "United States": "🇺🇸",
        "United Kingdom": "🇬🇧",
        "Germany": "🇩🇪",
        "Japan": "🇯🇵",
        "South Korea": "🇰🇷",
        "Italy": "🇮🇹",
        "France": "🇫🇷",
        "Sweden": "🇸🇪",
        "Croatia": "🇭🇷",
        "Vietnam": "🇻🇳",
    ]

    static func flag(for country: String) -> String? {
        flagsByCountry[country]
    }
}

#Preview {
    VStack(alignment: .leading, spacing: 20) {
        SpotStatsView(rarityTier: .common, productionStartYear: 1988, topSpeedMph: 125, countryOfOrigin: "Japan", layout: .inline)
        SpotStatsView(rarityTier: .ultraRare, productionStartYear: 2013, topSpeedMph: 217, countryOfOrigin: "Italy", layout: .stacked)
        SpotStatsView(rarityTier: nil, productionStartYear: nil, topSpeedMph: nil, layout: .inline)
    }
    .padding(16)
    .background(AppColor.background)
}
