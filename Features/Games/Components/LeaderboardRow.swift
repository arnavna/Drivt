import SwiftUI

struct LeaderboardRow: View {
    let entry: LeaderboardEntry
    var onTapAvatar: ((UUID) -> Void)? = nil

    var body: some View {
        HStack(spacing: 12) {
            Text("\(entry.rank)")
                .font(.caption.weight(.semibold))
                .foregroundColor(entry.rank == 1 ? GC.amber : GC.textFaint)
                .frame(width: 18, alignment: .center)

            AvatarView(
                displayName: entry.name,
                username: nil,
                avatarURL: nil,
                size: 30,
                onTap: entry.userID.map { id in { onTapAvatar?(id) } }
            )

            Text(entry.name)
                .font(.subheadline.weight(entry.isCurrentUser ? .semibold : .regular))
                .foregroundColor(entry.isCurrentUser ? GC.textMain : GC.textMuted)

            Spacer()

            Text("\(entry.points) pts")
                .font(.subheadline.weight(.medium))
                .foregroundColor(entry.isCurrentUser ? GC.orange : GC.textMuted)
        }
        .padding(.vertical, 8)
    }
}

#Preview {
    VStack(spacing: 0) {
        LeaderboardRow(entry: .init(rank: 1, name: "Declan",  points: 24, isCurrentUser: false))
        Divider().background(GC.border)
        LeaderboardRow(entry: .init(rank: 4, name: "You",     points: 14, isCurrentUser: true))
    }
    .padding(.horizontal, 16)
    .background(GC.raised)
}
