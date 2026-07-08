import SwiftUI

// A single fixed card frame — swiping pages through `dreamCars` so only
// the silhouette/info inside the frame changes, rather than scrolling a
// row of separate cards.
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

    @State private var selection = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GarageSectionHeader(
                title: "Dream cars",
                pageLabel: dreamCars.count > 1 ? "\(selection + 1)/\(dreamCars.count)" : nil,
                addLabel: "Add dream car",
                onAdd: onAdd
            )

            if dreamCars.isEmpty {
                emptyState
            } else {
                TabView(selection: $selection) {
                    ForEach(Array(dreamCars.enumerated()), id: \.offset) { index, car in
                        DreamCarCard(
                            car: car,
                            modifications: modifications[car.id, default: []],
                            silhouetteType: silhouetteType(car),
                            onTap: { onTap(car) },
                            onEdit: { onEdit(car) },
                            onDelete: { onDelete(car) }
                        )
                        .padding(.horizontal, 16)
                        .tag(index)
                    }
                }
                .frame(height: 165)
                .tabViewStyle(.page(indexDisplayMode: .never))

                if dreamCars.count > 1 {
                    CarouselPageDots(count: dreamCars.count, selection: selection)
                        .padding(.horizontal, 16)
                }
            }
        }
        .onChange(of: dreamCars.count) { _, newCount in
            if selection >= newCount { selection = max(0, newCount - 1) }
        }
    }

    private var emptyState: some View {
        Button(action: onAdd) {
            VStack(spacing: 4) {
                Image(systemName: "star")
                    .font(.system(size: 20))
                    .foregroundColor(GAC.textFaint)
                Text("No dream cars yet")
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(GAC.textMain)
                Text("Save the car you're chasing")
                    .font(.caption)
                    .foregroundColor(GAC.textFaint)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
            .background(GAC.raised)
            .cornerRadius(12)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(GAC.border, lineWidth: 1))
            .padding(.horizontal, 16)
        }
        .buttonStyle(.plain)
    }
}

private struct DreamCarCard: View {
    let car: GarageCar
    var modifications: [CarModification] = []
    /// Matched `car_definitions.silhouette_type` for this car — `nil`
    /// renders the neutral "fallback_car" asset.
    var silhouetteType: String? = nil
    var onTap: (() -> Void)? = nil
    var onEdit: (() -> Void)? = nil
    var onDelete: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .bottomTrailing) {
                GarageCarSilhouetteView(silhouetteType: silhouetteType)
                    .frame(height: 70)
                    .padding(.vertical, 10)

                if !modifications.isEmpty {
                    ModificationBadgeRow(modifications: modifications)
                        .padding(.trailing, 10)
                        .padding(.bottom, 5)
                }
            }

            Divider().background(GAC.border)

            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(car.displayTitle)
                            .font(.subheadline.bold())
                            .foregroundColor(GAC.textMain)
                    }
                    Spacer()
                    Text("Dream")
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(GAC.amber)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(GAC.amber.opacity(0.12))
                        .cornerRadius(4)

                    Menu {
                        if let onEdit { Button("Edit", systemImage: "pencil", action: onEdit) }
                        if let onDelete { Button("Delete", systemImage: "trash", role: .destructive, action: onDelete) }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.caption)
                            .foregroundColor(GAC.textFaint)
                            .padding(4)
                    }
                }
                Text(car.notes ?? "\(car.nickname.map { "\($0) · " } ?? "")Someday car")
                    .font(.caption)
                    .foregroundColor(GAC.textMuted)
                    .lineLimit(2)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .background(GAC.raised)
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(GAC.border, lineWidth: 1))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .onTapGesture { onTap?() }
    }
}

#Preview {
    DreamCarSection(dreamCars: [], onAdd: {}, onTap: { _ in }, onEdit: { _ in }, onDelete: { _ in })
        .background(GAC.bg)
}
