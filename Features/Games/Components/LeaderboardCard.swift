import SwiftUI

struct LeaderboardCard: View {
    let entries: [LeaderboardEntry]
    let group: String
    var onTapAvatar: ((UUID) -> Void)? = nil
    /// When provided, "See full leaderboard" navigates via this closure
    /// (e.g. to the full per-game screen) instead of expanding inline.
    var onSeeFullLeaderboard: (() -> Void)? = nil
    /// "spots" (default) for real Games leaderboards; forwarded to each row.
    var unitLabel: String = "spots"
    /// Shows a "Points"-style column label in the header's top-right,
    /// matching the "Spot Race" header text style — used by onboarding's
    /// mock card only. `nil` (default) hides it, matching today's header.
    var columnLabel: String? = nil

    @State private var expanded = false

    private var topEntries: [LeaderboardEntry] {
        expanded ? entries : Array(entries.prefix(3))
    }

    private var youEntry: LeaderboardEntry? {
        entries.first(where: { $0.isCurrentUser })
    }

    private var youVisibleInTop: Bool {
        topEntries.contains(where: { $0.isCurrentUser })
    }

    private var footerLabel: String {
        onSeeFullLeaderboard != nil ? "See full leaderboard" : (expanded ? "Show less" : "See full leaderboard")
    }

    private var footerIcon: String {
        onSeeFullLeaderboard != nil ? "chevron.right" : (expanded ? "chevron.up" : "chevron.down")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {

            // Header
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Leaderboard")
                        .font(.subheadline.bold())
                        .foregroundColor(GC.textMain)
                    Text("\(group) · This week")
                        .font(.caption)
                        .foregroundColor(GC.textFaint)
                }
                Spacer()
                if let columnLabel {
                    Text(columnLabel)
                        .font(.subheadline.bold())
                        .foregroundColor(GC.textMain)
                }
            }
            .padding(.bottom, 12)

            Divider().background(GC.border)

            // Top rows
            ForEach(topEntries.indices, id: \.self) { i in
                LeaderboardRow(entry: topEntries[i], onTapAvatar: onTapAvatar, unitLabel: unitLabel)
                if i < topEntries.count - 1 {
                    Divider().background(GC.border)
                }
            }

            // Always show "You" below a separator when collapsed and not in top 3
            if !expanded, let you = youEntry, !youVisibleInTop {
                Divider().background(GC.border)
                LeaderboardRow(entry: you, onTapAvatar: onTapAvatar, unitLabel: unitLabel)
            }

            Divider().background(GC.border).padding(.top, 2)

            Button {
                if let onSeeFullLeaderboard {
                    onSeeFullLeaderboard()
                } else {
                    withAnimation(.easeInOut(duration: 0.2)) { expanded.toggle() }
                }
            } label: {
                HStack {
                    Text(footerLabel)
                        .font(.caption.weight(.medium))
                        .foregroundColor(GC.textMuted)
                    Spacer()
                    Image(systemName: footerIcon)
                        .font(.caption)
                        .foregroundColor(GC.textFaint)
                }
                .padding(.top, 10)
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
}

#Preview {
    LeaderboardCard(entries: GamesMockData.leaderboard, group: "Olney Drivers")
        .padding(16)
        .background(GC.bg)
}
