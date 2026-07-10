import SwiftUI
import UIKit

/// Renders the transparent silhouette image matching an owned/dream car's
/// matched `car_definitions.silhouette_type` (e.g. "compact_suv_crossover"),
/// tinted to the car's stored `color`. The one shared component every
/// Garage/profile car card renders through — see `GarageCarCard`,
/// `GarageCarGridCell`, `DreamCarSection`, and `GarageCarDetailView.photoBlock`.
/// Asset names are expected to match `silhouette_type` values exactly (see
/// the valid category list in the silhouette-type migration) — no fragile
/// filename-guessing layer.
///
/// `silhouetteType` is expected to resolve to a real asset in normal
/// production rendering — every active `car_definitions` row a garage car
/// matches by make/model has one. A nil/blank/unmatched value is an
/// unexpected data gap, not a designed fallback path: it's logged in DEBUG
/// and rendered as a neutral SF Symbol placeholder, never a bundled
/// "fallback_car" image (that asset never existed — this view used to
/// silently reference it and render nothing).
///
/// Spotted cars are untouched by this — they always use the real spot
/// photo (see `CarDetailView`/`SpottedCarCell`), never a silhouette.
struct CarSilhouetteView: View {
    let silhouetteType: String?
    let carColor: String

    var body: some View {
        if let silhouetteType, !silhouetteType.isEmpty, UIImage(named: silhouetteType) != nil {
            Image(silhouetteType)
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .foregroundStyle(CarColorTint.color(for: carColor))
                .shadow(
                    color: CarColorTint.glow(for: carColor),
                    radius: CarColorTint.needsGlow(carColor) ? 2.5 : 0
                )
        } else {
            missingPlaceholder
        }
    }

    private var missingPlaceholder: some View {
        Image(systemName: "car.side")
            .font(.system(size: 28, weight: .light))
            .foregroundColor(GAC.textFaint)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onAppear { logMissingSilhouette() }
    }

    private func logMissingSilhouette() {
        #if DEBUG
        let reason = (silhouetteType?.isEmpty ?? true)
            ? "nil/blank"
            : "no asset named \"\(silhouetteType ?? "")\""
        print("[CarSilhouetteView] missing silhouette (\(reason)) — showing neutral placeholder")
        #endif
    }
}

// MARK: - Color normalization

/// Maps a car's stored `color` (picked from the closed `CarCatalog.colors`
/// list — see `GarageCarEditorView`) to a tint that stays visible against
/// the Night Drive dark background. A literal black/navy/maroon car color
/// would otherwise render as a near-invisible silhouette on `GAC.bg`/
/// `GAC.raised`, so the darkest colors are lightened and get a subtle glow;
/// anything unrecognized (old data predating the picker, etc.) falls to a
/// neutral visible gray rather than a guessed color.
enum CarColorTint {
    private static let mapping: [String: Color] = [
        "white":       Color(hex: "F7F2EA"),
        "pearl white": Color(hex: "F7F2EA"),
        "black":       Color(hex: "5C5C5C"),
        "matte black": Color(hex: "5C5C5C"),
        "charcoal":    Color(hex: "6E6E6E"),
        "silver":      Color(hex: "C9C9C9"),
        "gray":        Color(hex: "B8B8B8"),
        "red":         Color(hex: "E5484D"),
        "blue":        Color(hex: "4A8DFF"),
        "green":       Color(hex: "4CC96F"),
        "yellow":      Color(hex: "F5D547"),
        "orange":      Color(hex: "FF7A45"),
        "brown":       Color(hex: "9C6B45"),
        "beige":       Color(hex: "D8C4A0"),
        "gold":        Color(hex: "E0B84C"),
        "purple":      Color(hex: "A66FE0"),
        "maroon":      Color(hex: "B23A4A"),
        "navy":        Color(hex: "4A5FA0"),
        "teal":        Color(hex: "2FBFA8"),
        "bronze":      Color(hex: "B08D57"),
        "champagne":   Color(hex: "E8D9B5"),
    ]

    /// Colors dark/low-contrast enough on their own to need the subtle
    /// glow below for visibility against the near-black background.
    private static let needsGlowSet: Set<String> = ["black", "matte black", "charcoal", "navy", "maroon"]

    /// Neutral, clearly-visible gray — never a guessed paint color — for
    /// anything not in `mapping` (blank, or free-text data predating the
    /// closed color picker).
    private static let unknown = Color(hex: "BFB6AA")

    static func color(for rawColor: String) -> Color {
        mapping[normalize(rawColor)] ?? unknown
    }

    static func needsGlow(_ rawColor: String) -> Bool {
        needsGlowSet.contains(normalize(rawColor))
    }

    static func glow(for rawColor: String) -> Color {
        needsGlow(rawColor) ? color(for: rawColor).opacity(0.55) : .clear
    }

    private static func normalize(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

#Preview {
    VStack(spacing: 24) {
        HStack(spacing: 16) {
            CarSilhouetteView(silhouetteType: "compact_suv_crossover", carColor: "Red")
            CarSilhouetteView(silhouetteType: "sports_car", carColor: "Black")
            CarSilhouetteView(silhouetteType: "roadster", carColor: "White")
        }
        .frame(height: 90)

        HStack(spacing: 16) {
            CarSilhouetteView(silhouetteType: "muscle_car", carColor: "Silver")
            CarSilhouetteView(silhouetteType: "wagon", carColor: "Navy")
            CarSilhouetteView(silhouetteType: nil, carColor: "Blue")
        }
        .frame(height: 90)
    }
    .padding(24)
    .background(GAC.bg)
}
