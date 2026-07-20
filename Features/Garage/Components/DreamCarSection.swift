import SwiftUI
import NukeUI
import Nuke

/// "The big one" hero card (top dream car) + an "Also chasing" 2-col grid
/// for the rest. Capped at `maxCars` total — same shape as
/// `CarCarouselSection`, just with dream-flavored copy/badges.
///
/// Always renders both sections, even with zero dream cars — an empty tab
/// keeps the exact same `DreamCarCard` hero visible (car: nil), just with
/// placeholder copy, rather than swapping to a different empty-state layout.
struct DreamCarSection: View {
    let dreamCars: [GarageCar]
    var modifications: [UUID: [CarModification]] = [:]
    /// Resolves a car to its matched `car_definitions.silhouette_type` —
    /// see `GarageViewModel.silhouetteType(for:)`.
    var silhouetteType: (GarageCar) -> String? = { _ in nil }
    let onAdd: () -> Void
    let onTap: (GarageCar) -> Void
    let onEdit: (GarageCar) -> Void
    let onDelete: (GarageCar) -> Void
    /// Called with the final ordered array when the user taps "Done".
    var onCommitReorder: (([GarageCar]) -> Void)? = nil
    /// `false` when viewing someone else's garage — hides the "Add dream
    /// car" grid tile and the hero's empty-state add affordance.
    var allowAdd: Bool = true
    /// `false` when viewing someone else's garage — hides the hero card's
    /// edit/delete `Menu`. Grid cells never had one (see `GarageCarGridCell`).
    var allowEdit: Bool = true
    /// `false` when viewing someone else's garage — swaps the empty-hero
    /// copy from the owner-facing "Add your dream car" prompt to a static
    /// viewer-facing message.
    var isCurrentUser: Bool = true
    /// Forces the hero card's gradient/badge accent instead of deriving it
    /// from the car's `color` text via `GarageCar.mappedColor` — used by
    /// onboarding's static preview card, which wants the exact brand orange
    /// rather than the nearest keyword-matched system color. `nil`
    /// (default) preserves today's per-car derived accent everywhere else.
    var heroAccentColorOverride: Color? = nil
    /// `false` hides the "THE BIG ONE" hero section label — used by
    /// onboarding's static preview card, which wants just the hero card
    /// without the section chrome. `true` (default) preserves today's
    /// label everywhere else.
    var showHeroLabel: Bool = true

    static let maxCars = 3

    @State private var isReordering = false
    @State private var reorderDreamCars: [GarageCar] = []
    @State private var selectedSwapIndex: Int? = nil

    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    private var displayCars: [GarageCar] { isReordering ? reorderDreamCars : dreamCars }
    private var heroCar: GarageCar? { displayCars.first }
    private var gridCars: [GarageCar] { Array(displayCars.dropFirst()) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                if showHeroLabel {
                    sectionLabel("The big one")
                }
                DreamCarCard(
                    car: heroCar,
                    modifications: heroCar.flatMap { modifications[$0.id] } ?? [],
                    silhouetteType: heroCar.flatMap(silhouetteType),
                    onTap: heroCar.map { car in isReordering ? { handleSwapTap(index: 0) } : { onTap(car) } },
                    onEdit: (allowEdit && !isReordering ? heroCar : nil).map { car in { onEdit(car) } },
                    onDelete: (allowEdit && !isReordering ? heroCar : nil).map { car in { onDelete(car) } },
                    onAdd: allowAdd ? onAdd : {},
                    emptyTitle: isCurrentUser ? "Add your dream car" : "This user has no dream cars yet",
                    emptySubtitle: isCurrentUser ? "Save the car you're chasing someday" : "Check back later",
                    accentColorOverride: heroAccentColorOverride
                )
                .frame(height: 234)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .padding(.horizontal, 16)
                .opacity(isReordering ? (selectedSwapIndex == 0 ? 1.0 : 0.7) : 1.0)
                .scaleEffect(isReordering && selectedSwapIndex == 0 ? 1.03 : 1.0)
                .overlay {
                    if isReordering && selectedSwapIndex == 0 {
                        RoundedRectangle(cornerRadius: 12)
                            .strokeBorder(GAC.amber, lineWidth: 2)
                            .padding(.horizontal, 16)
                            .allowsHitTesting(false)
                    }
                }
            }
            .padding(.bottom, 24)

            // Nothing to show once the hero has taken the one dream car and
            // there's neither another car to grid out nor an add tile to
            // offer (`allowAdd: false`, e.g. onboarding's static preview) —
            // skip the section header entirely rather than leaving a
            // dangling "ALSO CHASING" label over an empty grid.
            if !gridCars.isEmpty || (allowAdd && !isReordering) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("ALSO CHASING")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(GAC.textFaint)
                        .kerning(0.5)
                    Spacer()
                    if allowEdit && dreamCars.count >= 2 {
                        Button {
                            if isReordering {
                                onCommitReorder?(reorderDreamCars)
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                    isReordering = false
                                    selectedSwapIndex = nil
                                }
                            } else {
                                reorderDreamCars = dreamCars
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                    isReordering = true
                                    selectedSwapIndex = nil
                                }
                            }
                        } label: {
                            Text(isReordering ? "Done" : "Reorder")
                                .font(.system(size: 12, weight: isReordering ? .bold : .medium))
                                .foregroundColor(isReordering ? GAC.amber : GAC.textFaint)
                        }
                    }
                }
                .padding(.horizontal, 16)
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(Array(gridCars.enumerated()), id: \.element.id) { index, car in
                        let globalIndex = index + 1
                        GarageCarGridCell(
                            car: car,
                            silhouetteType: silhouetteType(car),
                            subtitle: car.color ?? "",
                            modifications: modifications[car.id] ?? [],
                            onTap: isReordering ? { handleSwapTap(index: globalIndex) } : { onTap(car) }
                        )
                        .opacity(isReordering ? (selectedSwapIndex == globalIndex ? 1.0 : 0.7) : 1.0)
                        .scaleEffect(isReordering && selectedSwapIndex == globalIndex ? 1.03 : 1.0)
                        .overlay {
                            if isReordering && selectedSwapIndex == globalIndex {
                                RoundedRectangle(cornerRadius: 14)
                                    .strokeBorder(GAC.amber, lineWidth: 2)
                                    .allowsHitTesting(false)
                            }
                        }
                    }
                    if dreamCars.count < Self.maxCars && allowAdd && !isReordering {
                        GarageAddTile(icon: "star", label: "Add dream car", onAdd: onAdd)
                    }
                }
                .padding(.horizontal, 16)
            }
            }
        }
    }

    private func handleSwapTap(index: Int) {
        if let sel = selectedSwapIndex {
            if sel == index {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                    selectedSwapIndex = nil
                }
            } else {
                withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) {
                    reorderDreamCars.swapAt(sel, index)
                    selectedSwapIndex = nil
                }
            }
        } else {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                selectedSwapIndex = index
            }
        }
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.system(size: 12, weight: .bold))
            .foregroundColor(GAC.textFaint)
            .kerning(0.5)
            .padding(.horizontal, 16)
    }
}

/// Also serves as the "The big one" hero's empty state (`car == nil`) —
/// same gradient card, same layout, just placeholder copy and a tap target
/// that adds a dream car instead of opening one.
private struct DreamCarCard: View {
    let car: GarageCar?
    var modifications: [CarModification] = []
    /// Matched `car_definitions.silhouette_type` for this car — `nil`
    /// renders a neutral placeholder icon (see `CarSilhouetteView`).
    var silhouetteType: String? = nil
    var onTap: (() -> Void)? = nil
    var onEdit: (() -> Void)? = nil
    var onDelete: (() -> Void)? = nil
    /// Only used when `car == nil` — taps the empty-state card through to
    /// the add flow.
    var onAdd: (() -> Void)? = nil
    /// Only used when `car == nil` — swapped for a viewer-facing message
    /// ("This user has no dream cars yet") when viewing someone else's
    /// empty dream garage, instead of the owner-facing "Add your dream car"
    /// prompt.
    var emptyTitle: String = "Add your dream car"
    var emptySubtitle: String = "Save the car you're chasing someday"
    /// See `DreamCarSection.heroAccentColorOverride`.
    var accentColorOverride: Color? = nil

    var body: some View {
        // Same proportions as GarageCarCard's hero (silhouette height/
        // padding, info-block padding) — not just the same outer frame —
        // so the two hero cards read as identically sized, not just
        // identically bounded.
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
                    Image(systemName: "star")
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
                    // against `accentColor` itself — see GarageCarCard's
                    // hero for the same fix.
                    GarageHeroBadge(text: "Dream #1", color: accentColor)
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
                        .frame(minHeight: 18, alignment: .top)
                    }
                    Spacer()

                    if car != nil {
                        Menu {
                            if let onEdit { Button("Edit", systemImage: "pencil", action: onEdit) }
                            if let onDelete { Button("Delete", systemImage: "trash", role: .destructive, action: onDelete) }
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

                Spacer(minLength: 0)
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


    /// Same sharp accent-fade treatment as `GarageCarCard`'s hero. Tinted by
    /// the car's own paint color when recognized, falling back to amber (the
    /// "Dream #1" badge's existing color) instead of `GarageCarCard`'s blue,
    /// so an unrecognized/empty dream hero still reads as "Dream" not
    /// "Cars". Same gradient whether the card holds a real car or is the
    /// empty-state prompt, per the "reuse the exact card" rule.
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

    private var imageHeight: CGFloat {
        let hasNotes = !(car?.notes?.isEmpty ?? true)
        let hasMods  = !modifications.isEmpty
        if hasNotes { return 100 }
        if hasMods  { return 120 }
        return 160
    }

    private var accentColor: Color {
        accentColorOverride ?? car?.mappedColor ?? GAC.amber
    }
}

#Preview {
    DreamCarSection(dreamCars: [], onAdd: {}, onTap: { _ in }, onEdit: { _ in }, onDelete: { _ in })
        .background(GAC.bg)
}
