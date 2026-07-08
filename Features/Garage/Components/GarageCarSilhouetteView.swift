import SwiftUI
import UIKit

/// Renders the real silhouette image asset matching an owned/dream car's
/// matched `car_definitions.silhouette_type` (e.g. "compact_suv_crossover"),
/// replacing the old hand-drawn `Car2DSilhouette` placeholder for Garage
/// cards. Asset names are expected to match `silhouette_type` values
/// exactly (see the valid category list in the silhouette-type migration) —
/// no fragile filename-guessing layer.
///
/// Falls back to the neutral "fallback_car" asset whenever there's nothing
/// to match: `silhouetteType` is nil/blank, or no asset by that name exists
/// in the catalog. Spotted cars are untouched by this — they always use
/// the real spot photo (see `CarDetailView`/`SpottedCarCell`), never a
/// silhouette.
struct GarageCarSilhouetteView: View {
    let silhouetteType: String?

    private var assetName: String {
        if let silhouetteType, !silhouetteType.isEmpty, UIImage(named: silhouetteType) != nil {
            return silhouetteType
        }
        return "fallback_car"
    }

    var body: some View {
        Image(assetName)
            .resizable()
            .scaledToFit()
    }
}

#Preview {
    VStack(spacing: 24) {
        GarageCarSilhouetteView(silhouetteType: "compact_suv_crossover")
            .frame(width: 200, height: 90)
        GarageCarSilhouetteView(silhouetteType: "sports_car")
            .frame(width: 200, height: 90)
        GarageCarSilhouetteView(silhouetteType: nil)
            .frame(width: 200, height: 90)
    }
    .padding(24)
    .background(AppColor.background)
}
