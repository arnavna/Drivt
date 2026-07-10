import SwiftUI
import NukeUI
import Nuke

/// Real-data "Now Playing" card for an actual Spot Race game — same
/// visual shape as the older challenge-driven `NowPlayingCard` (status
/// row / title / progress / latest spot), but fed entirely from
/// `Game`/`GameLeaderboardEntry`/`GameQualifyingSpot`, never mock data.
struct SpotRaceNowPlayingCard: View {
    let game: Game
    /// The signed-in user's own leaderboard row for this game — `nil`
    /// before they've joined or scored.
    let myEntry: GameLeaderboardEntry?
    /// The most recent verified qualifying spot for this game — `nil`
    /// if nobody has scored yet.
    let latestSpot: GameQualifyingSpot?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Circle()
                    .fill(GC.orange)
                    .frame(width: 7, height: 7)
                Text("Now Playing")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(GC.orange)
                    .kerning(0.4)
                Spacer()
                if let timeRemainingLabel = game.timeRemainingLabel {
                    Text("Ends in \(timeRemainingLabel)")
                        .font(.caption.weight(.medium))
                        .foregroundColor(GC.amber)
                }
            }

            Text(game.title)
                .font(.title3.bold())
                .foregroundColor(GC.textMain)
                .padding(.top, 10)

            Text(game.winConditionTargetLabel)
                .font(.subheadline)
                .foregroundColor(GC.textMuted)
                .padding(.top, 2)

            Text(progressLabel)
                .font(.caption)
                .foregroundColor(GC.textFaint)
                .padding(.top, 6)

            latestSpotView
                .padding(.top, 14)
        }
        .padding(16)
        .background(GC.raised)
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(GC.border, lineWidth: 1)
        )
    }

    private var progressLabel: String {
        guard let myEntry else { return "Spot a car to get on the board." }
        return "You're at \(myEntry.totalPoints) pts · \(myEntry.qualifyingSpotCount) qualifying spots."
    }

    @ViewBuilder
    private var latestSpotView: some View {
        if let latestSpot {
            VStack(alignment: .leading, spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(GC.surface)
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(GC.border, lineWidth: 1))

                    if let urlString = latestSpot.imageURL, let url = URL(string: urlString) {
                        LazyImage(url: url) { state in
                            if let image = state.image {
                                image.resizable().scaledToFill()
                            } else {
                                fallbackIcon(for: latestSpot)
                            }
                        }
                        .processors([ImageProcessors.Resize(size: CGSize(width: 400, height: 158))])
                        .animation(.easeInOut(duration: 0.25))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    } else {
                        fallbackIcon(for: latestSpot)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 158)

                Text(captionText(for: latestSpot))
                    .font(.caption)
                    .foregroundColor(GC.textMuted)
                    .lineLimit(2)
            }
        } else {
            Text("No qualifying spots yet — go spot something!")
                .font(.caption)
                .foregroundColor(GC.textFaint)
        }
    }

    private func fallbackIcon(for spot: GameQualifyingSpot) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "car.fill")
                .font(.system(size: 40))
                .foregroundColor(GC.textFaint)
            Text(spot.displayTitle)
                .font(.caption.weight(.medium))
                .foregroundColor(GC.textMuted)
        }
    }

    private func captionText(for spot: GameQualifyingSpot) -> String {
        let location = spot.locationLabel.map { " near \($0)" } ?? ""
        return "\(spot.spotterLabel) spotted a \(spot.displayTitle)\(location)."
    }
}

#Preview {
    SpotRaceNowPlayingCard(
        game: Game(
            id: UUID(), creatorID: UUID(), groupID: nil, title: "Weekend Spot Race",
            gameType: .spotRace, winCondition: .mostPointsByEndTime, status: .active,
            visibility: .private, startsAt: .now, endsAt: .now.addingTimeInterval(3600 * 5),
            targetPoints: nil, targetRarityTier: nil, targetCarMake: nil, targetCarModel: nil,
            winnerUserID: nil, completedAt: nil, createdAt: .now, updatedAt: .now
        ),
        myEntry: nil,
        latestSpot: nil
    )
    .padding(16)
    .background(GC.bg)
}
