import SwiftUI

/// "Daily driver" hero card + a 2-col "Garage" grid for the rest of the
/// owned cars. Capped at `maxCars` total — once reached, the "Add a car"
/// tile drops out of the grid instead of erroring.
///
/// Daily driver status is purely positional: whichever car sits at index 0
/// of `cars` is the hero, full stop — no separate flag to toggle. Reordering
/// the list (e.g. a future drag-to-reorder) changes the hero automatically.
///
/// Always renders both sections, even with zero cars — an empty tab keeps
/// the exact same `GarageCarCard` hero visible (car: nil), just with
/// placeholder copy, rather than swapping to a different empty-state layout.
struct CarCarouselSection: View {
    let cars: [GarageCar]
    var modifications: [UUID: [CarModification]] = [:]
    /// Resolves a car to its matched `car_definitions.silhouette_type` —
    /// see `GarageViewModel.silhouetteType(for:)`.
    var silhouetteType: (GarageCar) -> String? = { _ in nil }
    let onAdd: () -> Void
    let onTap: (GarageCar) -> Void
    let onEdit: (GarageCar) -> Void
    let onDelete: (GarageCar) -> Void
    /// `false` when viewing someone else's garage — hides the "Add a car"
    /// grid tile and the hero's empty-state add affordance.
    var allowAdd: Bool = true
    /// `false` when viewing someone else's garage — hides the hero card's
    /// edit/delete `Menu`. Grid cells never had one (see `GarageCarGridCell`).
    var allowEdit: Bool = true
    /// `false` when viewing someone else's garage — swaps the empty-hero
    /// copy from the owner-facing "Add your daily driver" prompt to a
    /// static viewer-facing message.
    var isCurrentUser: Bool = true

    static let maxCars = 3

    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    /// Index 0 is the daily driver — positional, not a separate flag.
    private var heroCar: GarageCar? { cars.first }

    private var gridCars: [GarageCar] { Array(cars.dropFirst()) }

    var body: some View {
        // No gap between the hero card and the grid below it — they read
        // as one continuous "Cars" block rather than two separate sections.
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                sectionLabel("Daily driver")
                GarageCarCard(
                    car: heroCar,
                    modifications: heroCar.flatMap { modifications[$0.id] } ?? [],
                    silhouetteType: heroCar.flatMap(silhouetteType),
                    onTap: heroCar.map { car in { onTap(car) } },
                    onEdit: (allowEdit ? heroCar : nil).map { car in { onEdit(car) } },
                    onDelete: (allowEdit ? heroCar : nil).map { car in { onDelete(car) } },
                    onAdd: allowAdd ? onAdd : {},
                    emptyTitle: isCurrentUser ? "Add your daily driver" : "This user has no cars yet",
                    emptySubtitle: isCurrentUser ? "Show off the car you drive every day" : "Check back later"
                )
                .frame(height: 234)
                .padding(.horizontal, 16)
            }

            VStack(alignment: .leading, spacing: 10) {
                sectionLabel("Garage")
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(gridCars) { car in
                        GarageCarGridCell(
                            car: car,
                            silhouetteType: silhouetteType(car),
                            subtitle: car.color ?? "",
                            onTap: { onTap(car) }
                        )
                    }
                    if cars.count < Self.maxCars && allowAdd {
                        GarageAddTile(label: "Add a car", onAdd: onAdd)
                    }
                }
                .padding(.horizontal, 16)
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

#Preview {
    ScrollView {
        CarCarouselSection(
            cars: [],
            onAdd: {}, onTap: { _ in }, onEdit: { _ in }, onDelete: { _ in }
        )
    }
    .background(GAC.bg)
}
