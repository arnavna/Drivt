import SwiftUI
import UIKit

/// Renders the transparent silhouette image matching an owned/dream car's
/// matched `car_definitions.silhouette_type` (e.g. "compact_suv_crossover"),
/// resolved by a plain make/model lookup against the catalog — see
/// `GarageViewModel.silhouetteType(for:)`. No AI/inference involved
/// anywhere in this path; that's a separate concern entirely (the camera
/// spotting flow's `CarRecognitionService`). The one shared component every
/// Garage/profile car card renders through — see `GarageCarCard`,
/// `GarageCarGridCell`, `DreamCarSection`, and `GarageCarDetailView.photoBlock`.
/// Asset names are expected to match `silhouette_type` values exactly (see
/// the valid category list in the silhouette-type migration) — no fragile
/// filename-guessing layer.
///
/// Every silhouette renders in one flat neutral off-white, regardless of
/// the car's actual paint color — simpler and more consistent than
/// per-color tinting, and always legible on the Night Drive dark background.
///
/// A car whose make/model has no catalog match (or an unmatched/blank
/// `silhouetteType`) renders `defaultSilhouetteType` ("midsize_sedan") — a
/// real, already-imported asset, not an invented placeholder — instead of
/// a blank/broken-looking card. Logged in DEBUG so missing catalog matches
/// stay visible to us without showing degraded UI to the user.
///
/// Spotted cars are untouched by this — they always use the real spot
/// photo (see `CarDetailView`/`SpottedCarCell`), never a silhouette.
struct CarSilhouetteView: View {
    let silhouetteType: String?

    /// Generic stand-in for any car with no catalog match.
    private static let defaultSilhouetteType = "midsize_sedan"

    /// Flat neutral tint for every silhouette — same off-white already
    /// used for primary text (`GAC.textMain`), reused so it reads as
    /// deliberate rather than arbitrary.
    private static let tint = Color(hex: "F7F2EA")

    private var resolvedAssetName: String {
        if let silhouetteType, !silhouetteType.isEmpty, UIImage(named: silhouetteType) != nil {
            return silhouetteType
        }
        return Self.defaultSilhouetteType
    }

    var body: some View {
        GeometryReader { geo in
            Image(resolvedAssetName)
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .foregroundStyle(Self.tint)
                .frame(width: geo.size.width * (2.0 / 3.0))
                .frame(width: geo.size.width, height: geo.size.height)
        }
        .onAppear { logIfDefaulted() }
    }

    private func logIfDefaulted() {
        #if DEBUG
        guard resolvedAssetName == Self.defaultSilhouetteType,
              silhouetteType != Self.defaultSilhouetteType else { return }
        let reason = (silhouetteType?.isEmpty ?? true)
            ? "nil/blank"
            : "no asset named \"\(silhouetteType ?? "")\""
        print("[CarSilhouetteView] no catalog match (\(reason)) — using default sedan silhouette")
        #endif
    }
}

#Preview {
    HStack(spacing: 16) {
        CarSilhouetteView(silhouetteType: "compact_suv_crossover")
        CarSilhouetteView(silhouetteType: "sports_car")
        CarSilhouetteView(silhouetteType: nil)
    }
    .frame(height: 120)
    .padding(24)
    .background(GAC.bg)
}
