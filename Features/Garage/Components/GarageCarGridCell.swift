import SwiftUI
import NukeUI
import Nuke

/// Small 2-col grid card for the "Garage" (owned) and "Also chasing"
/// (dream) grids below each tab's hero card. Tap opens the full detail
/// sheet — unlike the hero card, there's no inline menu here; edit/delete
/// live in that detail sheet, matching the design's small grid tiles.
///
/// Selection state (opacity, scale, border glow) for reorder mode is
/// applied as modifiers by the parent — this card has no knowledge of
/// whether reordering is active.
struct GarageCarGridCell: View {
    let car: GarageCar
    var silhouetteType: String? = nil
    var subtitle: String = ""
    var modifications: [CarModification] = []
    let onTap: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Image section — ZStack so the view can claim all
            // remaining vertical space after the text block takes its
            // natural height, matching the hero card's proportion.
            ZStack {
                if !car.usesSilhouette,
                   let urlString = car.imageURL,
                   let url = URL(string: urlString) {
                    LazyImage(url: url) { state in
                        if let image = state.image {
                            image.resizable()
                                .scaledToFill()
                        } else if state.error != nil {
                            CarSilhouetteView(silhouetteType: silhouetteType)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                        } else {
                            CarSilhouetteView(silhouetteType: silhouetteType)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .shimmer()
                        }
                    }
                    .processors([ImageProcessors.Resize(size: CGSize(width: 300, height: 130))])
                    .animation(.easeInOut(duration: 0.35))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                } else {
                    CarSilhouetteView(silhouetteType: silhouetteType)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                }
            }
            .frame(height: 80)

            // Text block — takes its natural height; the ZStack above
            // is fixed at 80pt so the cell height never varies with image load state.
            VStack(alignment: .leading, spacing: 3) {
                Text(car.displayTitle)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(GAC.textMain)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    if subtitle.isEmpty {
                        Text(" ").font(.system(size: 12)).opacity(0)
                    } else {
                        CarColorValueView(colorValue: subtitle, showSwatch: false, fontSize: 12)
                            .lineLimit(1)
                    }
                    if !modifications.isEmpty {
                        Spacer(minLength: 0)
                        ModificationBadgeRow(modifications: modifications, maxVisible: 3, compact: true)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 6)
            .padding(.bottom, 8)
        }
        // Matches GarageAddTile's minHeight so a row of two real cars
        // doesn't collapse to a shorter height than a row paired with the
        // add tile — the silhouette itself has no intrinsic height
        // (GeometryReader-based), so without this the row shrinks to fit
        // just the text block.
        .frame(maxWidth: .infinity, minHeight: 110, alignment: .leading)
        .background(GAC.raised)
        .cornerRadius(14)
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(GAC.border, lineWidth: 1))
        // Faint ambient glow tinted by the car's own color — low opacity,
        // wide blur so it diffuses into the background rather than reading
        // as a sharp colored outline around the tile.
        .shadow(color: accentColor.opacity(0.1), radius: 12, x: 0, y: 3)
        .shadow(color: accentColor.opacity(0.06), radius: 16, x: 0, y: 5)
        .contentShape(RoundedRectangle(cornerRadius: 14))
        .onTapGesture(perform: onTap)
    }

    private var accentColor: Color {
        car.mappedColor ?? (car.carType == .dream ? GAC.amber : GAC.blue)
    }
}

#Preview {
    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
        GarageCarGridCell(
            car: GarageCar(
                id: UUID(), ownerID: UUID(), carType: .owned,
                make: "Mazda", model: "3", year: 2019, color: "Soul Red",
                nickname: nil, notes: nil, imageURL: nil, createdAt: .now, sortOrder: 0
            ),
            subtitle: "Soul Red",
            onTap: {}
        )
    }
    .padding(16)
    .background(GAC.bg)
}
