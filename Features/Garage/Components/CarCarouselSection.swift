import SwiftUI

/// "Daily driver" hero card + a 2-col "Garage" grid for the rest of the
/// owned cars. Capped at `maxCars` total — once reached, the "Add a car"
/// tile drops out of the grid instead of erroring.
struct CarCarouselSection: View {
    let cars: [GarageCar]
    let dailyDriverID: UUID?
    var modifications: [UUID: [CarModification]] = [:]
    /// Resolves a car to its matched `car_definitions.silhouette_type` —
    /// see `GarageViewModel.silhouetteType(for:)`.
    var silhouetteType: (GarageCar) -> String? = { _ in nil }
    let onAdd: () -> Void
    let onTap: (GarageCar) -> Void
    let onEdit: (GarageCar) -> Void
    let onDelete: (GarageCar) -> Void
    let onToggleDailyDriver: (GarageCar) -> Void

    static let maxCars = 3

    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    /// The daily driver if one's set, else just the first owned car — same
    /// "pick something to feature" fallback the old carousel's first page used.
    private var heroCar: GarageCar? {
        cars.first(where: { $0.id == dailyDriverID }) ?? cars.first
    }

    private var gridCars: [GarageCar] {
        guard let heroCar else { return [] }
        return cars.filter { $0.id != heroCar.id }
    }

    var body: some View {
        // No gap between the hero card and the grid below it — they read
        // as one continuous "Cars" block rather than two separate sections.
        VStack(alignment: .leading, spacing: 0) {
            if let heroCar {
                VStack(alignment: .leading, spacing: 10) {
                    sectionLabel("Daily driver")
                    GarageCarCard(
                        car: heroCar,
                        modifications: modifications[heroCar.id, default: []],
                        isDailyDriver: heroCar.id == dailyDriverID,
                        silhouetteType: silhouetteType(heroCar),
                        onTap: { onTap(heroCar) },
                        onEdit: { onEdit(heroCar) },
                        onDelete: { onDelete(heroCar) },
                        onToggleDailyDriver: { onToggleDailyDriver(heroCar) }
                    )
                    .frame(height: 210)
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
                        if cars.count < Self.maxCars {
                            GarageAddTile(label: "Add a car", onAdd: onAdd)
                        }
                    }
                    .padding(.horizontal, 16)
                }
            } else {
                emptyState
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

    private var emptyState: some View {
        Button(action: onAdd) {
            VStack(spacing: 6) {
                Image(systemName: "car.side")
                    .font(.system(size: 22))
                    .foregroundColor(GAC.textFaint)
                Text("No cars yet")
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(GAC.textMain)
                Text("Add your daily driver to get started")
                    .font(.caption)
                    .foregroundColor(GAC.textFaint)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 32)
            .background(GAC.raised)
            .cornerRadius(12)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(GAC.border, lineWidth: 1))
            .padding(.horizontal, 16)
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    ScrollView {
        CarCarouselSection(
            cars: [], dailyDriverID: nil,
            onAdd: {}, onTap: { _ in }, onEdit: { _ in }, onDelete: { _ in }, onToggleDailyDriver: { _ in }
        )
    }
    .background(GAC.bg)
}
