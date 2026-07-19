import SwiftUI

/// "Daily driver" hero card + a 2-col "Garage" grid for the rest of the
/// owned cars. Capped at `maxCars` total — once reached, the "Add a car"
/// tile drops out of the grid instead of erroring.
///
/// Daily driver status is purely positional: whichever car sits at index 0
/// of `cars` is the hero, full stop — no separate flag to toggle. The
/// "Reorder" toggle (visible only when `allowEdit` is true and there are
/// at least 2 owned cars) lets the user swap cars in/out of the hero slot
/// locally, then flush the new order to Supabase in a single write via
/// `onCommitReorder`.
struct CarCarouselSection: View {
    let cars: [GarageCar]
    var modifications: [UUID: [CarModification]] = [:]
    var silhouetteType: (GarageCar) -> String? = { _ in nil }
    let onAdd: () -> Void
    let onTap: (GarageCar) -> Void
    let onEdit: (GarageCar) -> Void
    let onDelete: (GarageCar) -> Void
    /// Called with the final ordered array when the user taps "Done".
    /// The caller is responsible for writing this to Supabase.
    var onCommitReorder: (([GarageCar]) -> Void)? = nil
    var allowAdd: Bool = true
    var allowEdit: Bool = true
    var isCurrentUser: Bool = true

    static let maxCars = 3

    @State private var isReordering = false
    @State private var reorderCars: [GarageCar] = []
    @State private var selectedSwapIndex: Int? = nil

    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    private var displayCars: [GarageCar] { isReordering ? reorderCars : cars }
    private var heroCar: GarageCar? { displayCars.first }
    private var gridCars: [GarageCar] { Array(displayCars.dropFirst()) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                sectionLabel("Daily driver")
                GarageCarCard(
                    car: heroCar,
                    modifications: heroCar.flatMap { modifications[$0.id] } ?? [],
                    silhouetteType: heroCar.flatMap(silhouetteType),
                    onTap: heroCar.map { car in isReordering ? { handleSwapTap(index: 0) } : { onTap(car) } },
                    onEdit: (allowEdit && !isReordering ? heroCar : nil).map { car in { onEdit(car) } },
                    onDelete: (allowEdit && !isReordering ? heroCar : nil).map { car in { onDelete(car) } },
                    onAdd: allowAdd ? onAdd : {},
                    emptyTitle: isCurrentUser ? "Add your daily driver" : "This user has no cars yet",
                    emptySubtitle: isCurrentUser ? "Show off the car you drive every day" : "Check back later"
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

            VStack(alignment: .leading, spacing: 10) {
                // "GARAGE" label with Reorder / Done toggle on the right
                HStack {
                    Text("GARAGE")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(GAC.textFaint)
                        .kerning(0.5)

                    Spacer()

                    if allowEdit && cars.count >= 2 {
                        Button {
                            if isReordering {
                                onCommitReorder?(reorderCars)
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                    isReordering = false
                                    selectedSwapIndex = nil
                                }
                            } else {
                                reorderCars = cars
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
                    if cars.count < Self.maxCars && allowAdd && !isReordering {
                        GarageAddTile(label: "Add a car", onAdd: onAdd)
                    }
                }
                .padding(.horizontal, 16)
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
                    reorderCars.swapAt(sel, index)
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

#Preview {
    ScrollView {
        CarCarouselSection(
            cars: [],
            onAdd: {}, onTap: { _ in }, onEdit: { _ in }, onDelete: { _ in }
        )
    }
    .background(GAC.bg)
}
