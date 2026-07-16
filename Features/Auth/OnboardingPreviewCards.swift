import SwiftUI

//
//  OnboardingPreviewCards.swift
//  Apex
//
//  "Real UI" preview cards for WelcomeView's onboarding carousel — hardcoded,
//  high-engagement mock data rendered through the app's actual feed/garage/
//  games UI (ActivityCarSpotCard, DreamCarSection, and ActiveGameView's
//  leaderboard row styling) instead of a generic illustrated carousel, so a
//  signed-out user's first look at the app matches what it actually looks
//  like once they're in. Tabs 1–2 reuse the real shared components directly,
//  fed through additive, default-off params (see each component's
//  `localImage`/`commentsDisabled`/`heroAccentColorOverride`) so nothing
//  here forks production views. Tab 3 re-implements `ActiveGameView`'s row
//  styling locally since the standalone `LeaderboardCard`/`LeaderboardRow`
//  pair it would otherwise reuse isn't used by any real screen anymore.
//

/// Tab 1's mock spot — a `SpotActivity` with no real DB row behind it.
enum OnboardingPreviewData {
    static let spotActivity = SpotActivity(
        id: UUID(),
        spot: Spot(
            id: UUID(),
            spotterID: UUID(),
            make: "Lamborghini",
            model: "Huracan",
            year: 2022,
            imageURL: nil,
            note: "I SPOTTED A LAMBORGHINI YOOOOO",
            spottedAt: .now
        ),
        actorID: UUID(),
        personName: "Ryder",
        avatarURL: nil,
        timeAgo: "2m"
    )
}

/// Tab 1 ("Spot Rare Cars") — the real `ActivityCarSpotCard` feed layout.
/// Profile tap is inert (`onTapPerson` left nil, same as every other
/// read-only use of this card elsewhere); likes/comments show live-looking
/// exaggerated counts but don't do anything, since there's no real activity
/// behind them. `showFullPhoto`'s tap-to-zoom still works — it's the card's
/// own internal state, untouched by any of this.
struct OnboardingSpotCard: View {
    var body: some View {
        ActivityCarSpotCard(
            spot: OnboardingPreviewData.spotActivity,
            likeCount: 142,
            isLiked: true,
            commentCount: 18,
            onToggleLike: {},
            localImage: Image("onboarding_huracan_hd"),
            commentsDisabled: true
        )
    }
}

/// Tab 2 ("Build Your Garage") — the real `DreamCarSection` hero layout with
/// one hardcoded dream car. `allowAdd`/`allowEdit` are false so the card
/// shows nothing tappable (no add tile, no edit/delete menu) since none of
/// it leads anywhere real during onboarding. Themed with the exact brand
/// orange via `heroAccentColorOverride` rather than relying on
/// `GarageCar.mappedColor`'s keyword match on "Orange", which would land on
/// SwiftUI's stock `.orange` instead.
struct OnboardingGarageCard: View {
    private let mockCar = GarageCar(
        id: UUID(),
        ownerID: UUID(),
        carType: .dream,
        make: "Lamborghini",
        model: "Huracan",
        year: 2022,
        color: "Orange",
        nickname: nil,
        notes: nil,
        imageURL: nil,
        createdAt: .now,
        sortOrder: 0
    )

    var body: some View {
        DreamCarSection(
            dreamCars: [mockCar],
            // `GarageViewModel.silhouetteType(for:)` would normally resolve
            // this via a real `car_definitions` catalog match — there's no
            // catalog lookup available here, so it's forced directly to a
            // known-good asset instead of leaving the closure at its default
            // `nil`, which renders `CarSilhouetteView`'s generic sedan
            // fallback instead of a Huracan-shaped silhouette.
            silhouetteType: { _ in "supercar_exotic" },
            onAdd: {},
            onTap: { _ in },
            onEdit: { _ in },
            onDelete: { _ in },
            allowAdd: false,
            allowEdit: false,
            heroAccentColorOverride: AppColor.brakeOrange
        )
    }
}

/// Tab 3 ("Beat Your Friends") — rebuilt against `ActiveGameView`'s live
/// leaderboard row styling (`gameLeaderboardRow`, `ActiveGameView.swift`
/// lines 292–335) instead of the old `LeaderboardCard`/`LeaderboardRow`
/// pair, which isn't used by any real screen anymore. Same rank-circle
/// (gold #1 badge), avatar, name, and bold point-total layout/colors as the
/// live in-game leaderboard. Avatar tap is inert (`AvatarView.onTap` left
/// nil); "View full leaderboard" is a no-op — nothing real to navigate to
/// during onboarding.
struct OnboardingLeaderboardCard: View {
    private let entries: [GameLeaderboardEntry] = [
        GameLeaderboardEntry(
            gameID: UUID(), userID: UUID(), displayName: "Ryder", username: nil,
            participantStatus: .joined, joinedAt: .now, totalPoints: 150,
            qualifyingSpotCount: 0, lastQualifyingSpotAt: nil, avatarURL: nil
        ),
        GameLeaderboardEntry(
            gameID: UUID(), userID: UUID(), displayName: "Sarah", username: nil,
            participantStatus: .joined, joinedAt: .now, totalPoints: 110,
            qualifyingSpotCount: 0, lastQualifyingSpotAt: nil, avatarURL: nil
        ),
        GameLeaderboardEntry(
            gameID: UUID(), userID: UUID(), displayName: "You", username: nil,
            participantStatus: .joined, joinedAt: .now, totalPoints: 95,
            qualifyingSpotCount: 0, lastQualifyingSpotAt: nil, avatarURL: nil
        ),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Leaderboard")
                .font(.subheadline.bold())
                .foregroundColor(GC.textMain)

            VStack(spacing: 8) {
                ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                    row(entry, rank: index + 1)
                }
            }

            Button(action: {}) {
                HStack {
                    Text("View full leaderboard")
                        .font(.caption.weight(.medium))
                        .foregroundColor(GC.textMuted)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundColor(GC.textFaint)
                }
                .padding(.top, 4)
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .background(GC.surface)
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(GC.border, lineWidth: 1))
    }

    /// Mirrors `ActiveGameView.gameLeaderboardRow` exactly (rank badge,
    /// avatar, name, bold point total, rank-1 gold/orange treatment).
    private func row(_ entry: GameLeaderboardEntry, rank: Int) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(rank == 1 ? GC.gold : GC.surface)
                    .frame(width: 28, height: 28)
                Text("\(rank)")
                    .font(.caption.weight(.bold))
                    .foregroundColor(rank == 1 ? GC.goldText : GC.textFaint)
            }
            AvatarView(
                displayName: entry.displayName,
                username: entry.username,
                avatarURL: entry.avatarURL,
                size: 32
            )
            Text(entry.displayLabel)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(GC.textMain)
            Spacer()
            Text("\(entry.totalPoints)")
                .font(.title3.weight(.bold))
                .foregroundColor(GC.textMain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(rank == 1 ? GC.orange.opacity(0.14) : GC.raised)
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(rank == 1 ? GC.orange.opacity(0.35) : GC.border, lineWidth: 1))
    }
}

#Preview {
    OnboardingSpotCard()
        .padding()
        .background(AppColor.background)
}

#Preview {
    OnboardingGarageCard()
        .background(AppColor.background)
}

#Preview {
    OnboardingLeaderboardCard()
        .padding()
        .background(AppColor.background)
}
