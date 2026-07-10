import SwiftUI
import NukeUI
import Nuke

/// "Most Recent Spot" card below the active-game hero — the latest real
/// qualifying spot for the featured game, with its actual photo, spotter,
/// and vague location. Fed from `GameQualifyingSpot`, never mock data.
struct MostRecentSpotCard: View {
    let spot: GameQualifyingSpot

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("MOST RECENT SPOT")
                .font(.caption.weight(.bold))
                .foregroundColor(GC.textFaint)
                .kerning(0.5)

            HStack(spacing: 12) {
                thumbnail

                VStack(alignment: .leading, spacing: 3) {
                    Text("+\(spot.pointsCounted) POINT\(spot.pointsCounted == 1 ? "" : "S")")
                        .font(.caption2.weight(.bold))
                        .foregroundColor(GC.orange)

                    Text(spot.displayTitle)
                        .font(.subheadline.bold())
                        .foregroundColor(GC.textMain)

                    Text("Spotted by \(spot.spotterLabel)")
                        .font(.caption)
                        .foregroundColor(GC.textMuted)

                    Text(timeAndLocation)
                        .font(.caption)
                        .foregroundColor(GC.textFaint)
                }

                Spacer(minLength: 0)
            }
        }
        .padding(16)
        .background(GC.raised)
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(GC.border, lineWidth: 1)
        )
    }

    @ViewBuilder
    private var thumbnail: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8)
                .fill(GC.surface)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(GC.border, lineWidth: 1))

            if let urlString = spot.imageURL, let url = URL(string: urlString) {
                LazyImage(url: url) { state in
                    if let image = state.image {
                        image.resizable().scaledToFill()
                    } else {
                        Image(systemName: "car.fill")
                            .font(.system(size: 18))
                            .foregroundColor(GC.textFaint)
                    }
                }
                .processors([ImageProcessors.Resize(size: CGSize(width: 120, height: 120))])
                .animation(.easeInOut(duration: 0.25))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            } else {
                Image(systemName: "car.fill")
                    .font(.system(size: 18))
                    .foregroundColor(GC.textFaint)
            }
        }
        .frame(width: 60, height: 60)
    }

    private var timeAndLocation: String {
        let time = relativeTime(spot.createdAt)
        guard let location = spot.locationLabel, !location.isEmpty else { return time }
        return "\(time) · \(location)"
    }

    private func relativeTime(_ date: Date) -> String {
        let s = -date.timeIntervalSinceNow
        if s < 60 { return "Just now" }
        if s < 3600 { return "\(Int(s / 60))m ago" }
        if s < 86400 { return "\(Int(s / 3600))h ago" }
        return "\(Int(s / 86400))d ago"
    }
}

#Preview {
    MostRecentSpotCard(
        spot: GameQualifyingSpot(
            entryID: UUID(), gameID: UUID(), spotID: UUID(), userID: UUID(),
            pointsCounted: 1, qualifiesForWinCondition: false, createdAt: .now.addingTimeInterval(-2160),
            make: "Honda", model: "Odyssey", year: nil, imageURL: nil,
            locationLabel: "Brookeville, MD", displayName: "You", username: nil
        )
    )
    .padding(16)
    .background(GC.bg)
}
