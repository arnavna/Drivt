import SwiftUI

struct ActiveGameView: View {
    @StateObject private var viewModel: ActiveGameViewModel
    @State private var previewedUserID: UUID?

    init(gameID: UUID) {
        _viewModel = StateObject(wrappedValue: ActiveGameViewModel(gameID: gameID))
    }

    var body: some View {
        ZStack {
            GC.bg.ignoresSafeArea()

            if viewModel.isLoading && viewModel.details == nil {
                ProgressView().tint(GC.textFaint)
            } else if let details = viewModel.details {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        header(details.game)

                        if details.game.status == .completed {
                            completedBanner(details.game)
                        }

                        if viewModel.needsToJoin {
                            joinBanner
                        }

                        if let myEntry = viewModel.myLeaderboardEntry {
                            yourProgressCard(myEntry, game: details.game)
                        }

                        leaderboardSection(details.leaderboard)
                        participantsSection(details.participants)
                        recentSpotsSection(details.recentSpots)

                        if !details.topSpots.isEmpty {
                            topSpotsSection(details.topSpots)
                        }

                        Spacer(minLength: 24)
                    }
                    .padding(16)
                }
            } else if let errorMessage = viewModel.errorMessage {
                Text(errorMessage)
                    .font(.subheadline)
                    .foregroundColor(GC.textMuted)
                    .padding(24)
            }
        }
        .navigationTitle(viewModel.details?.game.title ?? "Game")
        .navigationBarTitleDisplayMode(.inline)
        .task { await viewModel.load() }
        .refreshable { await viewModel.load() }
        .sheet(item: $previewedUserID) { userID in
            ProfilePreviewView(userID: userID)
        }
    }

    // MARK: - Header

    private func header(_ game: Game) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle()
                    .fill(game.status == .active ? GC.orange : GC.textFaint)
                    .frame(width: 7, height: 7)
                Text(game.status == .active ? "Active" : game.status.rawValue.capitalized)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(game.status == .active ? GC.orange : GC.textFaint)
                    .kerning(0.4)
                Spacer()
                if let timeRemainingLabel = game.timeRemainingLabel {
                    Text("Ends in \(timeRemainingLabel)")
                        .font(.caption.weight(.medium))
                        .foregroundColor(GC.amber)
                }
            }
            Text(game.winConditionTargetLabel)
                .font(.caption)
                .foregroundColor(GC.textMuted)
        }
        .padding(14)
        .background(GC.raised)
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(GC.border, lineWidth: 1))
    }

    private func completedBanner(_ game: Game) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Game over")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(GC.textMain)
            if let winnerName = winnerDisplayName(game) {
                Text("\(winnerName) won.")
                    .font(.caption)
                    .foregroundColor(GC.textMuted)
            } else {
                Text("Nobody scored before this one ended.")
                    .font(.caption)
                    .foregroundColor(GC.textMuted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(GC.orange.opacity(0.12))
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(GC.orange.opacity(0.4), lineWidth: 1))
    }

    private func winnerDisplayName(_ game: Game) -> String? {
        guard let winnerID = game.winnerUserID else { return nil }
        return viewModel.details?.participants.first { $0.participant.userID == winnerID }?.displayLabel
    }

    private var joinBanner: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("You're invited")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(GC.textMain)
            Text("Join to start scoring — spots you've already logged won't count, only ones from the moment you join.")
                .font(.caption)
                .foregroundColor(GC.textMuted)

            Button {
                Task { await viewModel.join() }
            } label: {
                if viewModel.isJoining {
                    ProgressView().tint(GC.bg)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(GC.orange)
                        .cornerRadius(8)
                } else {
                    Text("Join game")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(GC.bg)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(GC.orange)
                        .cornerRadius(8)
                }
            }
            .disabled(viewModel.isJoining)
        }
        .padding(14)
        .background(GC.raised)
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(GC.border, lineWidth: 1))
    }

    // MARK: - Your progress

    private func yourProgressCard(_ entry: GameLeaderboardEntry, game: Game) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text("Your progress")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(GC.textFaint)
                    .textCase(.uppercase)
                    .kerning(0.4)
                Text("\(entry.totalPoints) pts · \(entry.qualifyingSpotCount) qualifying spots")
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(GC.textMain)
            }
            Spacer()
        }
        .padding(14)
        .background(GC.surface)
        .cornerRadius(10)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(GC.border, lineWidth: 1))
    }

    // MARK: - Leaderboard

    private func leaderboardSection(_ entries: [GameLeaderboardEntry]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Leaderboard")
            VStack(spacing: 0) {
                ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                    gameLeaderboardRow(entry, rank: index + 1)
                    if index < entries.count - 1 {
                        Divider().background(GC.border)
                    }
                }
                if entries.isEmpty {
                    Text("No participants yet.")
                        .font(.caption)
                        .foregroundColor(GC.textFaint)
                        .padding(.vertical, 8)
                }
            }
            .padding(14)
            .background(GC.raised)
            .cornerRadius(12)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(GC.border, lineWidth: 1))
        }
    }

    private func gameLeaderboardRow(_ entry: GameLeaderboardEntry, rank: Int) -> some View {
        let isMe = entry.userID == viewModel.currentUserID
        return HStack(spacing: 12) {
            Text("\(rank)")
                .font(.caption.weight(.semibold))
                .foregroundColor(rank == 1 ? GC.amber : GC.textFaint)
                .frame(width: 18, alignment: .center)
            AvatarView(
                displayName: entry.displayName,
                username: entry.username,
                avatarURL: nil,
                size: 30,
                onTap: { previewedUserID = entry.userID }
            )
            Text(entry.displayLabel)
                .font(.subheadline.weight(isMe ? .semibold : .regular))
                .foregroundColor(isMe ? GC.textMain : GC.textMuted)
            if entry.participantStatus == .invited {
                Text("invited")
                    .font(.caption2.weight(.medium))
                    .foregroundColor(GC.textFaint)
            }
            Spacer()
            Text("\(entry.totalPoints) pts")
                .font(.subheadline.weight(.medium))
                .foregroundColor(isMe ? GC.orange : GC.textMuted)
        }
        .padding(.vertical, 8)
    }

    // MARK: - Participants

    private func participantsSection(_ participants: [GameParticipantProfile]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Participants (\(participants.count))")
            FlowWrapText(participants.map { participant in
                participant.displayLabel + (participant.participant.status == .invited ? " (invited)" : "")
            })
        }
    }

    // MARK: - Recent qualifying spots

    private func recentSpotsSection(_ spots: [GameQualifyingSpot]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Recent qualifying spots")
            if spots.isEmpty {
                emptySpotsCard("No qualifying spots yet — go spot something!")
            } else {
                VStack(spacing: 8) {
                    ForEach(spots.prefix(10)) { spot in
                        qualifyingSpotRow(spot)
                    }
                }
            }
        }
    }

    private func topSpotsSection(_ spots: [GameQualifyingSpot]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Top spots")
            VStack(spacing: 8) {
                ForEach(spots.prefix(5)) { spot in
                    qualifyingSpotRow(spot)
                }
            }
        }
    }

    private func qualifyingSpotRow(_ spot: GameQualifyingSpot) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(spot.displayTitle)
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(GC.textMain)
                Text("\(spot.spotterLabel) · \(spot.locationLabel ?? "Unknown area")")
                    .font(.caption)
                    .foregroundColor(GC.textFaint)
            }
            Spacer()
            Text("+\(spot.pointsCounted)")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(GC.orange)
        }
        .padding(12)
        .background(GC.raised)
        .cornerRadius(10)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(GC.border, lineWidth: 1))
    }

    private func emptySpotsCard(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundColor(GC.textFaint)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(GC.raised)
            .cornerRadius(10)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(GC.border, lineWidth: 1))
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.subheadline.bold())
            .foregroundColor(GC.textMain)
    }
}

/// Small wrapping tag list — participants don't need a full list/row
/// treatment, just a readable, wrapping summary.
private struct FlowWrapText: View {
    let items: [String]
    init(_ items: [String]) { self.items = items }

    private let columns = [GridItem(.adaptive(minimum: 100), spacing: 8)]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
            ForEach(items, id: \.self) { item in
                Text(item)
                    .font(.caption.weight(.medium))
                    .foregroundColor(GC.textMuted)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(GC.raised)
                    .cornerRadius(8)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(GC.border, lineWidth: 1))
            }
        }
    }
}

#Preview {
    NavigationStack {
        ActiveGameView(gameID: UUID())
    }
}
