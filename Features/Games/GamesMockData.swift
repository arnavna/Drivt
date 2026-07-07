import SwiftUI

// MARK: - Local theme colors

enum GC {
    static let bg       = Color(hex: "0D0C0A")
    static let surface  = Color(hex: "18140F")
    static let raised   = Color(hex: "211B14")
    static let border   = Color(hex: "33281E")
    static let orange   = Color(hex: "FF5538")
    static let textMain = Color(hex: "F7F2EA")
    static let textMuted = Color(hex: "A69A8D")
    static let textFaint = Color(hex: "6F665E")
    static let amber    = Color(hex: "FFB84D")
    static let teal     = Color(hex: "18BFA3")
    static let blue     = Color(hex: "4A8DFF")
    static let green    = Color(hex: "4CC96F")
}

extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let r = Double((int >> 16) & 0xFF) / 255
        let g = Double((int >> 8)  & 0xFF) / 255
        let b = Double( int        & 0xFF) / 255
        self.init(red: r, green: g, blue: b)
    }
}

// MARK: - Data models

struct ActiveGame {
    let title: String
    let group: String
    let timeLeft: String
    let carsSpotted: Int
    let carsTotal: Int
    let recentCar: SpottedCar
    let mediaCount: Int
}

struct SpottedCar {
    let year: String
    let make: String
    let model: String
    let spottedBy: String
    let location: String
}

struct LeaderboardEntry {
    let rank: Int
    let name: String
    let spots: Int
    let isCurrentUser: Bool
    /// `nil` for static mock rows (no real person to preview); real
    /// leaderboards (Games, Challenge) always set this, and it's what a
    /// tapped avatar opens a profile preview for.
    let userID: UUID?

    init(rank: Int, name: String, spots: Int, isCurrentUser: Bool, userID: UUID? = nil) {
        self.rank = rank
        self.name = name
        self.spots = spots
        self.isCurrentUser = isCurrentUser
        self.userID = userID
    }
}

struct GameOption {
    let name: String
    let description: String
    let metadata: String
    /// Only "Spot Race" is real for v1 — the other two stay visible (not
    /// deleted, to avoid restructuring this section) but disabled, so
    /// they don't read as broken/tappable-but-does-nothing.
    var isComingSoon: Bool = false
}

// MARK: - Mock data

enum GamesMockData {
    static let activeGame = ActiveGame(
        title: "Car Spotting",
        group: "Olney Drivers",
        timeLeft: "5h 12m",
        carsSpotted: 10,
        carsTotal: 15,
        recentCar: SpottedCar(
            year: "2021",
            make: "Subaru",
            model: "Crosstrek",
            spottedBy: "Ronald",
            location: "near Georgia Ave"
        ),
        mediaCount: 4
    )

    static let leaderboard: [LeaderboardEntry] = [
        .init(rank: 1, name: "Declan",  spots: 24, isCurrentUser: false),
        .init(rank: 2, name: "Heacy",   spots: 19, isCurrentUser: false),
        .init(rank: 3, name: "Dhrusha", spots: 16, isCurrentUser: false),
        .init(rank: 4, name: "You",     spots: 14, isCurrentUser: true),
    ]

    static let gameOptions: [GameOption] = [
        .init(
            name: "Spot Race",
            description: "Race friends to points or a specific car.",
            metadata: "Timed or first-to · private game"
        ),
        .init(
            name: "Territory Capture",
            description: "Claim roads by driving through them.",
            metadata: "Coming soon",
            isComingSoon: true
        ),
        .init(
            name: "Spot Bingo",
            description: "Fill a board with car types you spot.",
            metadata: "Coming soon",
            isComingSoon: true
        ),
    ]
}
