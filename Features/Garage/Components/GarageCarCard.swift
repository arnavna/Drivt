import SwiftUI
import NukeUI
import Nuke

/// Renders whichever car is at index 0 of the owned-cars list — "Daily
/// driver" status is purely positional (see `CarCarouselSection.heroCar`),
/// not a separate flag anyone toggles, so this card always shows the badge
/// whenever it holds a real car.
///
/// Also serves as the "Daily driver" hero's empty state (`car == nil`) —
/// same gradient card, same layout, just placeholder copy and a tap target
/// that adds a car instead of opening one. Keeps the hero visible instead
/// of swapping to a different empty-state layout when there are no cars.
struct GarageCarCard: View {
    let car: GarageCar?
    var modifications: [CarModification] = []
    /// Matched `car_definitions.silhouette_type` for this car, resolved by
    /// `GarageViewModel.silhouetteType(for:)` — `nil` renders a neutral
    /// placeholder icon (see `CarSilhouetteView`).
    var silhouetteType: String? = nil
    var onTap: (() -> Void)? = nil
    var onEdit: (() -> Void)? = nil
    var onDelete: (() -> Void)? = nil
    /// Only used when `car == nil` — taps the empty-state card through to
    /// the add flow.
    var onAdd: (() -> Void)? = nil
    /// Only used when `car == nil` — swapped for a viewer-facing message
    /// ("This user has no cars yet") when viewing someone else's empty
    /// garage, instead of the owner-facing "Add your daily driver" prompt.
    var emptyTitle: String = "Add your daily driver"
    var emptySubtitle: String = "Show off the car you drive every day"

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                if let car {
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
                                    .padding(12)
                            } else {
                                CarSilhouetteView(silhouetteType: silhouetteType)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .padding(12)
                                    .shimmer()
                            }
                        }
                        .processors([ImageProcessors.Resize(size: CGSize(width: 600, height: 280))])
                        .animation(.easeInOut(duration: 0.35))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipped()
                    } else {
                        CarSilhouetteView(silhouetteType: silhouetteType)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .padding(12)
                    }
                } else {
                    // `.frame(height:)` alone only constrains height — in
                    // the leading-aligned outer VStack, the icon's small
                    // intrinsic width then left-aligns it instead of
                    // centering it. `maxWidth: .infinity` (default center
                    // alignment) spans the full card width so the icon
                    // actually centers within it.
                    Image(systemName: "car.side")
                        .font(.system(size: 32, weight: .light))
                        .foregroundColor(GAC.textFaint)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(12)
                }
            }
            .frame(height: imageHeight)
            .clipped()
            .overlay(alignment: .topLeading) {
                if car != nil {
                    // `GarageHeroBadge` picks WCAG-contrasting text color
                    // against `accentColor` itself, so a light car color
                    // (e.g. "Pearl White") no longer produces unreadable
                    // white-on-white.
                    GarageHeroBadge(text: "Daily driver", color: accentColor)
                        .padding(10)
                }
            }

            Divider().background(GAC.border)

            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(car?.displayTitle ?? emptyTitle)
                            .font(.system(size: 19, weight: .bold))
                            .foregroundColor(GAC.textMain)
                        SwiftUI.Group {
                            if let car {
                                HStack(spacing: 0) {
                                    if let nickname = car.nickname {
                                        Text(nickname + " · ")
                                            .font(.system(size: 14, weight: .medium))
                                            .foregroundColor(GAC.textMuted)
                                    }
                                    if let color = car.color {
                                        CarColorValueView(colorValue: color, showSwatch: false, fontSize: 14)
                                    }
                                }
                            } else {
                                Text(emptySubtitle)
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundColor(GAC.textMuted)
                            }
                        }
                        // Locks the title's position regardless of
                        // whether this line has content — a car with no
                        // nickname/color otherwise collapses to near-zero
                        // height and pulls the title down to fill the gap.
                        .frame(minHeight: 18, alignment: .top)
                    }
                    Spacer()

                    if car != nil, onEdit != nil || onDelete != nil {
                        Menu {
                            if let onEdit {
                                Button("Edit", systemImage: "pencil", action: onEdit)
                            }
                            if let onDelete {
                                Button("Delete", systemImage: "trash", role: .destructive, action: onDelete)
                            }
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.subheadline)
                                .foregroundColor(GAC.textFaint)
                                .padding(6)
                        }
                    }
                }
                .padding(.top, 12)

                if let notes = car?.notes, !notes.isEmpty {
                    Divider().background(GAC.border).padding(.top, 4)
                    HStack(alignment: .top, spacing: 8) {
                        Text(notes)
                            .font(.system(size: 13, weight: .regular))
                            .foregroundColor(GAC.textMuted)
                            .lineLimit(3)
                            .padding(.top, 6)
                        Spacer(minLength: 0)
                        if !modifications.isEmpty {
                            ModificationBadgeRow(modifications: modifications, compact: true)
                                .padding(.top, 6)
                        }
                    }
                } else if !modifications.isEmpty {
                    Divider().background(GAC.border).padding(.top, 4)
                    HStack {
                        Spacer()
                        ModificationBadgeRow(modifications: modifications, compact: true)
                            .padding(.top, 6)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(heroGradient)
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(GAC.border, lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .onTapGesture {
            if car != nil {
                onTap?()
            } else {
                onAdd?()
            }
        }
    }

    /// Sharp accent-tinted gradient fading into the card's normal dark
    /// surface by ~65% down — matches the design's hero treatment. Tinted
    /// by the car's own paint color when recognized (falls back to the
    /// same blue used elsewhere in Garage otherwise), so the accent reads
    /// as this specific car's color, not a generic app accent. Same
    /// gradient shape whether the card holds a real car or is the
    /// empty-state prompt, per the "reuse the exact card" rule — just a
    /// lighter tint when empty.
    private var heroGradient: LinearGradient {
        LinearGradient(
            gradient: Gradient(stops: [
                .init(color: accentColor.opacity(car != nil ? 0.38 : 0.16), location: 0),
                .init(color: GAC.raised, location: 0.65),
            ]),
            startPoint: UnitPoint(x: 0.2, y: 0),
            endPoint: UnitPoint(x: 0.8, y: 1)
        )
    }

    /// The car's mapped paint color (see `GarageCar.mappedColor`), falling
    /// back to `GAC.blue` (the app's existing default accent) when there's
    /// no car or no recognizable color keyword, so this never regresses the
    /// previous static look.
    private var accentColor: Color {
        car?.mappedColor ?? GAC.blue
    }

    // Notes (up to 3 lines ~54pt) need more vertical room than mods alone,
    // so the image area steps down in two tiers to keep all text visible
    // within the fixed 234pt card boundary.
    private var imageHeight: CGFloat {
        let hasNotes = !(car?.notes?.isEmpty ?? true)
        let hasMods  = !modifications.isEmpty
        if hasNotes { return 100 }
        if hasMods  { return 120 }
        return 160
    }

}

#Preview {
    VStack(spacing: 16) {
        GarageCarCard(
            car: GarageCar(
                id: UUID(), ownerID: UUID(), carType: .owned,
                make: "Mazda", model: "MX-5", year: 2019, color: "Soul Red",
                nickname: "The Weekend Car", notes: "Track days only, don't daily this.",
                imageURL: nil, usesSilhouette: false, createdAt: .now, sortOrder: 0
            ),
            onEdit: {}, onDelete: {}
        )
        .frame(height: 234)

        GarageCarCard(car: nil, onAdd: {})
            .frame(height: 234)
    }
    .padding(16)
    .background(GAC.bg)
}
