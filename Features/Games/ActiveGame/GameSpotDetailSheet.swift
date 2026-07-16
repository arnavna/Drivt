import SwiftUI

/// The same `ActivityCarSpotCard` Detail Mode Garage/Home/Map use, reached
/// by tapping a row in `ActiveGameView`'s "Recent qualifying spots" list.
/// A small Games-specific wrapper rather than reusing `GarageSpotDetailView`
/// directly — that one's own chrome says "← Garage," which would be wrong
/// context here. `ActivityCarSpotCard` itself still uses `AppColor` (not
/// `GC`), same as everywhere else it's embedded — only this screen's own
/// chrome matches the Games palette.
///
/// Built from a `GameQualifyingSpot`'s already-fetched fields, not a fresh
/// query — no spotter avatar, note, or rarity-stats data exists in that
/// source, so the card just falls back to its own built-in placeholders
/// for those (initials badge, "No notes added," no stats block).
struct GameSpotDetailSheet: View {
    let spotActivity: SpotActivity

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            GC.bg.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Button {
                        dismiss()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.down")
                                .font(.system(size: 14, weight: .semibold))
                            Text("Close")
                                .font(.subheadline.weight(.medium))
                        }
                        .foregroundColor(GC.textMuted)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 8)

                    ActivityCarSpotCard(spot: spotActivity, isDetailView: true)
                        .padding(.bottom, 24)
                }
            }
        }
    }
}

#Preview {
    GameSpotDetailSheet(
        spotActivity: SpotActivity(
            id: UUID(),
            spot: Spot(
                id: UUID(), spotterID: UUID(), make: "Subaru", model: "WRX", year: 2020,
                imageURL: nil, locationLabel: "near Philadelphia, PA", spottedAt: .now
            ),
            actorID: UUID(),
            personName: "You",
            avatarURL: nil,
            timeAgo: "2h ago"
        )
    )
}
