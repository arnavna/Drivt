import Combine

//
//  HomeModels.swift
//  Apex
//
//  Local fake-data models for the Home screen. No networking — static
//  sample data only.
//

import Foundation

/// The user's daily driver, shown in the compact car strip.
struct CurrentCar {
    let owner: String
    let year: String
    let model: String
    let location: String
}

/// Small status card on Home (progress toward the active challenge).
struct HomeChallenge {
    let title: String
    let progress: Int
    let total: Int
    let endsIn: String

    var fraction: Double {
        guard total > 0 else { return 0 }
        return Double(progress) / Double(total)
    }
}

/// Kind of friend activity in the feed.
enum ActivityKind {
    case spot    // spotted a car (teal)
    case drive   // logged a drive (orange)
    case garage  // added a car to garage (blue)
    case social  // friend joined / friend_accepted (green)
    case game    // game_won / game_progress (amber)
}

/// A single entry in the friend activity feed.
struct ActivityItem: Identifiable {
    let id = UUID()
    /// `nil` for static sample rows — real feed rows always have one, and
    /// it's what a tapped avatar opens a profile preview for.
    let actorID: UUID?
    let person: String
    let avatarURL: String?
    let kind: ActivityKind
    let action: String
    let place: String
    let timeAgo: String
    /// Set only for garage/dream-car (and modification) activities — lets
    /// the row show a tappable photo that navigates to the car's detail page.
    let carRef: ActivityCarRef?

    init(
        actorID: UUID? = nil,
        person: String,
        avatarURL: String? = nil,
        kind: ActivityKind,
        action: String,
        place: String,
        timeAgo: String,
        carRef: ActivityCarRef? = nil
    ) {
        self.actorID = actorID
        self.person = person
        self.avatarURL = avatarURL
        self.kind = kind
        self.action = action
        self.place = place
        self.timeAgo = timeAgo
        self.carRef = carRef
    }
}

/// Lightweight, navigable reference to a car shown in the activity feed —
/// carries just enough to render a read-only detail screen without a
/// second network round-trip.
struct ActivityCarRef: Identifiable, Hashable {
    let id: UUID
    let make: String
    let model: String
    let year: Int?
    let color: String?
    let nickname: String?
    let imageURL: String?
    let carType: CarCategory

    var displayTitle: String {
        if let year { return "\(year) \(make) \(model)" }
        return "\(make) \(model)"
    }
}

/// Static sample data so Home renders without a backend.
enum HomeSampleData {
    static let currentCar = CurrentCar(
        owner: "You",
        year: "2019",
        model: "Mazda MX-5",
        location: "Olney"
    )

    static let challenge = HomeChallenge(
        title: "Car Spotting",
        progress: 10,
        total: 15,
        endsIn: "5h 12m"
    )

    static let activity: [ActivityItem] = [
        ActivityItem(person: "Rohan", kind: .spot,
                     action: "spotted a Civic Si", place: "Georgia Ave", timeAgo: "12m"),
        ActivityItem(person: "Dev", kind: .drive,
                     action: "logged a 12-mile drive", place: "Norbeck", timeAgo: "48m"),
        ActivityItem(person: "Savar", kind: .garage,
                     action: "added a WRX to his garage", place: "Rockville", timeAgo: "2h"),
        ActivityItem(person: "Declan", kind: .spot,
                     action: "spotted a GT3", place: "Downtown Silver Spring", timeAgo: "3h"),
        ActivityItem(person: "Arnav", kind: .drive,
                     action: "logged a 28-mile drive", place: "ICC", timeAgo: "5h"),
        ActivityItem(person: "Dhrusha", kind: .spot,
                     action: "spotted an M3", place: "Bethesda", timeAgo: "Yesterday"),
        ActivityItem(person: "Heacy", kind: .garage,
                     action: "added a Crosstrek to her garage", place: "UMD", timeAgo: "Yesterday")
    ]
}
