import SwiftUI
import NukeUI
import Nuke

/// "Most Recent Spot" — matches the corresponding block in
/// `Games Screen.dc.html` exactly. Fed from `GameQualifyingSpot`, never
/// mock data.
struct MostRecentSpotCard: View {
    let spot: GameQualifyingSpot

    var body: some View {
        // The label is a plain sibling above the card, not inside its
        // background/border — matches the reference, which renders
        // "MOST RECENT SPOT" as its own unstyled div, separate from the
        // bordered photo card below it.
        VStack(alignment: .leading, spacing: 10) {
            Text("MOST RECENT SPOT")
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(GC.textOnDark(0.4))
                .textCase(.uppercase)
                .kerning(0.6)

            HStack(spacing: 16) {
                thumbnail

                VStack(alignment: .leading, spacing: 4) {
                    Text("+\(spot.pointsCounted) POINT\(spot.pointsCounted == 1 ? "" : "S")")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(GC.teal)

                    Text(spot.displayTitle)
                        .font(.system(size: 19, weight: .heavy))
                        .foregroundColor(GC.textMain)

                    Text("Spotted by \(spot.spotterLabel)")
                        .font(.system(size: 14))
                        .foregroundColor(GC.textOnDark(0.55))
                        .padding(.top, 0)

                    Text(timeAndLocation)
                        .font(.system(size: 13))
                        .foregroundColor(GC.textOnDark(0.4))
                }

                Spacer(minLength: 0)

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(GC.textOnDark(0.3))
            }
            .padding(16)
            .background(GC.overlay(0.035))
            .cornerRadius(24)
            .overlay(RoundedRectangle(cornerRadius: 24).stroke(GC.overlay(0.07), lineWidth: 1))
        }
    }

    @ViewBuilder
    private var thumbnail: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18)
                .fill(GC.overlay(0.05))

            if let urlString = spot.imageURL,
               let url = URL(string: urlString)?.supabaseThumbnail(width: 92, height: 92) {
                LazyImage(url: url) { state in
                    if let image = state.image {
                        image.resizable().scaledToFill()
                    } else {
                        Image(systemName: "car.fill")
                            .font(.system(size: 18))
                            .foregroundColor(GC.textOnDark(0.3))
                    }
                }
                .processors([ImageProcessors.Resize(size: CGSize(width: 184, height: 184))])
                .animation(.easeInOut(duration: 0.25))
                .clipShape(RoundedRectangle(cornerRadius: 18))
            } else {
                Image(systemName: "car.fill")
                    .font(.system(size: 18))
                    .foregroundColor(GC.textOnDark(0.3))
            }
        }
        .frame(width: 92, height: 92)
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
