import SwiftUI

/// Small 2-col grid card for the "Garage" (owned) and "Also chasing"
/// (dream) grids below each tab's hero card. Tap opens the full detail
/// sheet — unlike the hero card, there's no inline menu here; edit/delete
/// live in that detail sheet, matching the design's small grid tiles.
///
/// When `isReordering` is true the card renders action-button overlays
/// instead of the normal tap-to-detail behaviour:
///   • Crown button — promotes this car to Daily Driver (index 0).
///   • Swap button  — shifts left in the grid (only shown when there's a
///     neighbour to the left, i.e. `onShift != nil`).
struct GarageCarGridCell: View {
    let car: GarageCar
    var silhouetteType: String? = nil
    var subtitle: String = ""
    var modifications: [CarModification] = []
    let onTap: () -> Void
    var isReordering: Bool = false
    /// Called when the user taps the crown icon to make this the daily driver.
    var onMakeDaily: (() -> Void)? = nil
    /// Called when the user taps the swap icon to shift left in the grid.
    /// `nil` means there is no left neighbour (this car is already first in
    /// the grid) so the button is hidden.
    var onShift: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // An explicit height (not left to size naturally) keeps every
            // grid row a consistent height regardless of a given car's
            // aspect ratio — a boxy off-road SUV and a low, long wagon
            // silhouette would otherwise each claim a different natural
            // height at the same width, making grid rows uneven.
            CarSilhouetteView(silhouetteType: silhouetteType)
                .frame(maxWidth: .infinity)
                .overlay(alignment: .bottomTrailing) {
                    if !modifications.isEmpty && !isReordering {
                        ModificationBadgeRow(modifications: modifications)
                            .padding(.trailing, 4)
                            .padding(.bottom, 10)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if isReordering {
                        reorderButtons
                            .padding(.top, 6)
                            .padding(.trailing, 6)
                            .transition(.opacity.combined(with: .scale(scale: 0.85, anchor: .topTrailing)))
                    }
                }

            VStack(alignment: .leading, spacing: 3) {
                Text(car.displayTitle)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(GAC.textMain)
                    .lineLimit(1)
                // Always rendered (never conditionally omitted) so the
                // title's position stays locked whether or not this car has
                // a subtitle — an omitted second line shortened the whole
                // VStack, making the title sit at a different height than
                // in cells that do have one. Invisible instead of gone when
                // empty, so it still reserves its line height.
                Text(subtitle.isEmpty ? " " : subtitle)
                    .font(.system(size: 12, weight: .regular))
                    .foregroundColor(GAC.textFaint)
                    .lineLimit(1)
                    .opacity(subtitle.isEmpty ? 0 : 1)
            }
        }
        .padding(10)
        // Matches GarageAddTile's minHeight so a row of two real cars
        // doesn't collapse to a shorter height than a row paired with the
        // add tile — the silhouette itself has no intrinsic height
        // (GeometryReader-based), so without this the row shrinks to fit
        // just the text block.
        .frame(maxWidth: .infinity, minHeight: 136, alignment: .leading)
        .background(GAC.raised)
        .cornerRadius(14)
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(
            isReordering ? GAC.amber.opacity(0.35) : GAC.border,
            lineWidth: isReordering ? 1.5 : 1
        ))
        // Faint ambient glow tinted by the car's own color — low opacity,
        // wide blur so it diffuses into the background rather than reading
        // as a sharp colored outline around the tile.
        .shadow(color: accentColor.opacity(0.1), radius: 12, x: 0, y: 3)
        .shadow(color: accentColor.opacity(0.06), radius: 16, x: 0, y: 5)
        .contentShape(RoundedRectangle(cornerRadius: 14))
        .onTapGesture(perform: onTap)
    }

    @ViewBuilder
    private var reorderButtons: some View {
        HStack(spacing: 4) {
            // Shift left in the grid — hidden when this car is already
            // the first grid item (onShift == nil).
            if let onShift {
                reorderButton(icon: "arrow.left", action: onShift)
            }
            // Promote to Daily Driver slot.
            if let onMakeDaily {
                reorderButton(icon: "crown.fill", action: onMakeDaily)
            }
        }
    }

    private func reorderButton(icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(GAC.amber)
                .frame(width: 28, height: 28)
                .background(GAC.raised.opacity(0.92))
                .cornerRadius(7)
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(GAC.amber.opacity(0.5), lineWidth: 1))
        }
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
