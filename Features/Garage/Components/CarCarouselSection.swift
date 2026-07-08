import SwiftUI

// A single fixed card frame — swiping pages through `cars` so only the
// silhouette/info inside the frame changes, rather than scrolling a
// row of separate cards.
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

    @State private var selection = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GarageSectionHeader(
                title: "Your cars",
                pageLabel: cars.count > 1 ? "\(selection + 1)/\(cars.count)" : nil,
                addLabel: "Add car",
                onAdd: onAdd
            )

            if cars.isEmpty {
                emptyState
            } else {
                TabView(selection: $selection) {
                    ForEach(Array(cars.enumerated()), id: \.offset) { index, car in
                        GarageCarCard(
                            car: car,
                            modifications: modifications[car.id, default: []],
                            isDailyDriver: car.id == dailyDriverID,
                            silhouetteType: silhouetteType(car),
                            onTap: { onTap(car) },
                            onEdit: { onEdit(car) },
                            onDelete: { onDelete(car) },
                            onToggleDailyDriver: { onToggleDailyDriver(car) }
                        )
                        .padding(.horizontal, 16)
                        .tag(index)
                    }
                }
                .frame(height: 210)
                .tabViewStyle(.page(indexDisplayMode: .never))

                if cars.count > 1 {
                    CarouselPageDots(count: cars.count, selection: selection)
                        .padding(.horizontal, 16)
                }
            }
        }
        .onChange(of: cars.count) { _, newCount in
            if selection >= newCount { selection = max(0, newCount - 1) }
        }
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
    CarCarouselSection(
        cars: [], dailyDriverID: nil,
        onAdd: {}, onTap: { _ in }, onEdit: { _ in }, onDelete: { _ in }, onToggleDailyDriver: { _ in }
    )
    .background(GAC.bg)
}
