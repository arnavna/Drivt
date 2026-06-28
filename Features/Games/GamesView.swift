import SwiftUI

struct GamesView: View {
    var body: some View {
        ZStack {
            GC.bg.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {

                    // Header
                    HStack {
                        Text("Games")
                            .font(.title2.bold())
                            .foregroundColor(GC.textMain)
                        Spacer()
                        HStack(spacing: 14) {
                            Image(systemName: "bell")
                                .font(.system(size: 17))
                                .foregroundColor(GC.textMuted)
                            Circle()
                                .fill(GC.raised)
                                .frame(width: 30, height: 30)
                                .overlay(
                                    Text("AN")
                                        .font(.caption2.bold())
                                        .foregroundColor(GC.textMain)
                                )
                                .overlay(
                                    Circle().stroke(GC.border, lineWidth: 1)
                                )
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 6)

                    NowPlayingCard(game: GamesMockData.activeGame)
                        .padding(.horizontal, 16)

                    LeaderboardCard(
                        entries: GamesMockData.leaderboard,
                        group: GamesMockData.activeGame.group
                    )
                    .padding(.horizontal, 16)

                    StartGameSection(options: GamesMockData.gameOptions)
                        .padding(.horizontal, 16)

                    Spacer(minLength: 40)
                }
                .padding(.vertical, 8)
            }
        }
    }
}

#Preview {
    GamesView()
}
