import Combine

//
//  HomeModels.swift
//  Apex
//
//  Display models for the Home screen, populated from real data by
//  HomeViewModel. `HomeSampleData` at the bottom is preview-only.
//

import Foundation

/// A single entry in the friend activity feed — one of the two high-value
/// post types the redesigned Home feed shows (see `HomeViewModel.toItem`).
/// Minor notifications (garage adds, drives, friend joins, challenge
/// progress) are filtered out server-side in `ActivityService.fetchHomeFeed`
/// and never reach this layer.
enum ActivityItem: Identifiable {
    case spot(SpotActivity)
    case gameWin(GameWinActivity)

    var id: UUID {
        switch self {
        case .spot(let a):    return a.id
        case .gameWin(let a): return a.id
        }
    }
}

/// A friend spotting a car in the wild — the feed's star post type. Backed
/// by a `car_spotted` activity joined to its `car_spots` row.
struct SpotActivity: Identifiable {
    /// The `activities` row id.
    let id: UUID
    /// The `car_spots` row id — keys into `SpotLikeService`'s
    /// `spot_likes` summaries for the card's heart button.
    let spotID: UUID
    let actorID: UUID
    let personName: String
    let avatarURL: String?
    let make: String
    let model: String
    let imageURL: String?
    let note: String?
    let place: String
    let timeAgo: String

    var displayTitle: String { "\(make) \(model)" }
}

/// A friend winning a game, with the other participants who played it —
/// each name renders as a tappable hook to that person's profile.
struct GameWinActivity: Identifiable {
    /// The `activities` row id.
    let id: UUID
    let winner: PersonRef
    /// Accepted/joined participants other than the winner — see
    /// `HomeViewModel.toItem`'s `.gameWon` case for the filtering.
    let otherPlayers: [PersonRef]
    let timeAgo: String
}

/// Minimal, tappable person reference — an avatar/name hook to a profile,
/// shared by both activity card types.
struct PersonRef: Identifiable, Hashable {
    let id: UUID
    let name: String
    let avatarURL: String?
}

/// Static sample data — preview-only (see each file's `#Preview`), never
/// rendered in production. The daily-driver strip and friend-activity feed
/// are both backed by real data in `HomeViewModel`.
enum HomeSampleData {
    static let activity: [ActivityItem] = [
        .spot(SpotActivity(
            id: UUID(), spotID: UUID(), actorID: UUID(), personName: "Rohan", avatarURL: nil,
            make: "Honda", model: "Civic Si", imageURL: nil, note: "Clean fitment on this one",
            place: "Georgia Ave", timeAgo: "12m"
        )),
        .spot(SpotActivity(
            id: UUID(), spotID: UUID(), actorID: UUID(), personName: "Declan", avatarURL: nil,
            make: "Porsche", model: "GT3", imageURL: nil, note: nil,
            place: "Downtown Silver Spring", timeAgo: "3h"
        )),
        .gameWin(GameWinActivity(
            id: UUID(),
            winner: PersonRef(id: UUID(), name: "Dev", avatarURL: nil),
            otherPlayers: [
                PersonRef(id: UUID(), name: "Savar", avatarURL: nil),
                PersonRef(id: UUID(), name: "Arnav", avatarURL: nil)
            ],
            timeAgo: "5h"
        ))
    ]
}
