import SwiftUI

/// "The big one" hero card (top dream car) + an "Also chasing" 2-col grid
/// for the rest. Capped at `maxCars` total — same shape as
/// `CarCarouselSection`, just with dream-flavored copy/badges.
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

    static let maxCars = 3

    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    private var heroCar: GarageCar? { dreamCars.first }
    private var gridCars: [GarageCar] { Array(dreamCars.dropFirst()) }

    var body: some View {
        // No gap between the hero card and the grid below it — they read
        // as one continuous "Dream" block, matching the Cars tab.
        VStack(alignment: .leading, spacing: 0) {
            if let heroCar {
                VStack(alignment: .leading, spacing: 10) {
                    sectionLabel("The big one")
                    DreamCarCard(
                        car: heroCar,
                        modifications: modifications[heroCar.id, default: []],
                        silhouetteType: silhouetteType(heroCar),
                        onTap: { onTap(heroCar) },
                        onEdit: { onEdit(heroCar) },
                        onDelete: { onDelete(heroCar) }
                    )
                    .frame(height: 210)
                    .padding(.horizontal, 16)
                }

                VStack(alignment: .leading, spacing: 10) {
                    sectionLabel("Also chasing")
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(gridCars) { car in
                            GarageCarGridCell(
                                car: car,
                                silhouetteType: silhouetteType(car),
                                subtitle: car.notes ?? "Someday car",
                                onTap: { onTap(car) }
                            )
                        }
                        if dreamCars.count < Self.maxCars {
                            GarageAddTile(icon: "star", label: "Add dream car", onAdd: onAdd)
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
        // Same proportions as GarageCarCard's hero (silhouette height/
        // padding, info-block padding) — not just the same outer frame —
        // so the two hero cards read as identically sized, not just
        // identically bounded.
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .bottomTrailing) {
                GarageCarSilhouetteView(silhouetteType: silhouetteType)
                    .frame(height: 80)
                    .padding(.vertical, 12)

                if !modifications.isEmpty {
                    ModificationBadgeRow(modifications: modifications)
                        .padding(.trailing, 10)
                        .padding(.bottom, 6)
                }
            }
            .overlay(alignment: .topLeading) {
                GarageHeroBadge(text: "Dream #1", color: GAC.amber)
                    .padding(10)
            }

            Divider().background(GAC.border)

            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(car.displayTitle)
                            .font(.system(size: 19, weight: .bold))
                            .foregroundColor(GAC.textMain)
                        Text(car.notes ?? "\(car.nickname.map { "\($0) · " } ?? "")Someday car")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(GAC.textMuted)
                            .lineLimit(2)
                    }
                    Spacer()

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
                .padding(.top, 12)
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 12)
        }
        .background(heroGradient)
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(GAC.border, lineWidth: 1))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .onTapGesture { onTap?() }
    }

    /// Same sharp accent-fade treatment as `GarageCarCard`'s hero, tinted
    /// amber to match the "Dream #1" badge instead of blue.
    private var heroGradient: LinearGradient {
        LinearGradient(
            gradient: Gradient(stops: [
                .init(color: GAC.amber.opacity(0.38), location: 0),
                .init(color: GAC.raised, location: 0.65),
            ]),
            startPoint: UnitPoint(x: 0.2, y: 0),
            endPoint: UnitPoint(x: 0.8, y: 1)
        )
    }
}

#Preview {
    DreamCarSection(dreamCars: [], onAdd: {}, onTap: { _ in }, onEdit: { _ in }, onDelete: { _ in })
        .background(GAC.bg)
}
