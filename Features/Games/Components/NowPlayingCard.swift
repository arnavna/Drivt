import SwiftUI

struct NowPlayingCard: View {
    let game: ActiveGame

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {

            // Status row
            HStack(spacing: 6) {
                Circle()
                    .fill(GC.orange)
                    .frame(width: 7, height: 7)
                Text("Now Playing")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(GC.orange)
                    .kerning(0.4)
                Spacer()
                Text("Ends in \(game.timeLeft)")
                    .font(.caption.weight(.medium))
                    .foregroundColor(GC.amber)
            }

            // Game title + group
            Text(game.title)
                .font(.title3.bold())
                .foregroundColor(GC.textMain)
                .padding(.top, 10)

            Text(game.group)
                .font(.subheadline)
                .foregroundColor(GC.textMuted)
                .padding(.top, 2)

            // Progress
            Text("You're \(game.carsSpotted) / \(game.carsTotal) cars in.")
                .font(.caption)
                .foregroundColor(GC.textFaint)
                .padding(.top, 6)

            // Car media + carousel
            SpottedCarCarousel(car: game.recentCar, mediaCount: game.mediaCount)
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
}

#Preview {
    NowPlayingCard(game: GamesMockData.activeGame)
        .padding(16)
        .background(GC.bg)
}
