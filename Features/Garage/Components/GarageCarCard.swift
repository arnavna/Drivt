import SwiftUI

struct GarageCarCard: View {
    let car: GarageCar
    var modifications: [CarModification] = []
    var isDailyDriver: Bool = false
    /// Matched `car_definitions.silhouette_type` for this car, resolved by
    /// `GarageViewModel.silhouetteType(for:)` — `nil` renders the neutral
    /// "fallback_car" asset (see `GarageCarSilhouetteView`).
    var silhouetteType: String? = nil
    var onTap: (() -> Void)? = nil
    var onEdit: (() -> Void)? = nil
    var onDelete: (() -> Void)? = nil
    var onToggleDailyDriver: (() -> Void)? = nil

    var body: some View {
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
                if isDailyDriver {
                    GarageHeroBadge(text: "Daily driver", color: GAC.blue)
                        .padding(10)
                }
            }

            Divider().background(GAC.border)

            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(car.displayTitle)
                            .font(.system(size: 19, weight: .bold))
                            .foregroundColor(GAC.textMain)
                        Text(subtitle)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(GAC.textMuted)
                    }
                    Spacer()

                    if onEdit != nil || onDelete != nil || onToggleDailyDriver != nil {
                        Menu {
                            if let onToggleDailyDriver {
                                Button(isDailyDriver ? "Remove as daily driver" : "Set as daily driver",
                                       systemImage: isDailyDriver ? "star.slash" : "star",
                                       action: onToggleDailyDriver)
                            }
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

                if let notes = car.notes, !notes.isEmpty {
                    Divider().background(GAC.border).padding(.top, 4)
                    Text(notes)
                        .font(.system(size: 13, weight: .regular))
                        .foregroundColor(GAC.textMuted)
                        .lineLimit(3)
                        .padding(.top, 6)
                }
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

    /// Sharp accent-tinted gradient fading into the card's normal dark
    /// surface by ~65% down — matches the design's hero treatment. Tied to
    /// the same blue used by the "Daily driver" badge (cars don't carry a
    /// paint hex in this schema, unlike the design mock) so the accent
    /// reads as one consistent color, not two unrelated ones.
    private var heroGradient: LinearGradient {
        LinearGradient(
            gradient: Gradient(stops: [
                .init(color: GAC.blue.opacity(isDailyDriver ? 0.38 : 0.16), location: 0),
                .init(color: GAC.raised, location: 0.65),
            ]),
            startPoint: UnitPoint(x: 0.2, y: 0),
            endPoint: UnitPoint(x: 0.8, y: 1)
        )
    }

    private var subtitle: String {
        [car.nickname, car.color].compactMap { $0 }.joined(separator: " · ")
    }
}

#Preview {
    GarageCarCard(
        car: GarageCar(
            id: UUID(), ownerID: UUID(), carType: .owned,
            make: "Mazda", model: "MX-5", year: 2019, color: "Soul Red",
            nickname: "The Weekend Car", notes: "Track days only, don't daily this.",
            imageURL: nil, createdAt: .now
        ),
        isDailyDriver: true,
        onEdit: {}, onDelete: {}, onToggleDailyDriver: {}
    )
    .frame(height: 260)
    .padding(16)
    .background(GAC.bg)
}
