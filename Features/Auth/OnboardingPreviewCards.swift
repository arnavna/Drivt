import SwiftUI

//
//  OnboardingPreviewCards.swift
//  Apex
//
//  "Real UI" preview cards for WelcomeView's onboarding carousel — hardcoded,
//  high-engagement mock data rendered through the app's actual feed/garage/
//  games components (ActivityCarSpotCard, DreamCarSection, LeaderboardCard)
//  instead of a generic illustrated carousel, so a signed-out user's first
//  look at the app matches what it actually looks like once they're in.
//  Every mock is fed through additive, default-off params on the real
//  components (see each component's `localImage`/`commentsDisabled`/
//  `unitLabel`/`columnLabel`) — nothing here forks the production views.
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

#Preview {
    OnboardingSpotCard()
        .padding()
        .background(AppColor.background)
}

#Preview {
    OnboardingGarageCard()
        .background(AppColor.background)
}
