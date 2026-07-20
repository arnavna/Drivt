import SwiftUI

// MARK: - Local theme colors

enum GC {
    // Screen background — exact match to "Games Screen"/"New Game" reference.
    static let bg       = Color(hex: "0A0A0C")
    static let surface  = Color(hex: "18140F")
    static let raised   = Color(hex: "211B14")
    static let border   = Color(hex: "33281E")

    // Two-tone accent, per the reference: `orange` is for fills (buttons,
    // live dot, radio dots), `orangeText` is a lighter shade used only for
    // on-dark accent *text* (LIVE label, "View full leaderboard", winner
    // pill, "Create New Group"/"Invite Friends" copy). Using one shade for
    // both, like the old palette did, is visibly flatter than the reference.
    static let orange     = Color(hex: "FF0000")
    static let orangeText = Color(hex: "FF2E2E")

    static let textMain = Color(hex: "F6F3EF")
    static let textMuted = Color(hex: "A69A8D")
    static let textFaint = Color(hex: "6F665E")
    static let amber    = Color(hex: "FFB84D")
    static let teal     = Color(hex: "2DD9C4")
    static let blue     = Color(hex: "4A8DFF")
    static let green    = Color(hex: "4CC96F")
    /// The one red in this palette — reserved for destructive actions
    /// (Delete/Leave Game) and the countdown ring's under-1-hour state.
    /// Never used for rank or rarity, which stay orange/`RarityTier
    /// .badgeColor` respectively.
    static let red      = Color(hex: "FF5A52")

    // Rank-1 leaderboard badge — gold, distinct from every other accent.
    static let gold     = Color(hex: "FFC94A")
    static let goldText = Color(hex: "3A2200")

    /// On-dark text at a given reference opacity — the reference expresses
    /// nearly all secondary/tertiary text as one base color
    /// (rgba(245,241,236,·)) at different alphas rather than discrete named
    /// colors. Pass the exact alpha from the spec (e.g. 0.4, 0.45, 0.85)
    /// instead of picking the nearest named swatch.
    static func textOnDark(_ opacity: Double) -> Color {
        Color(hex: "F5F1EC").opacity(opacity)
    }

    /// Translucent white card/border overlay at a given reference opacity —
    /// same rationale as `textOnDark`, for the 0.035–0.14 surface/border
    /// values used throughout instead of the old fixed `surface`/`raised`.
    static func overlay(_ opacity: Double) -> Color {
        Color.white.opacity(opacity)
    }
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
    let points: Int
    let isCurrentUser: Bool
    /// `nil` for static mock rows (no real person to preview); real
    /// leaderboards (Games, Challenge) always set this, and it's what a
    /// tapped avatar opens a profile preview for.
    let userID: UUID?

    init(rank: Int, name: String, points: Int, isCurrentUser: Bool, userID: UUID? = nil) {
        self.rank = rank
        self.name = name
        self.points = points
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
        .init(rank: 1, name: "Declan",  points: 24, isCurrentUser: false),
        .init(rank: 2, name: "Heacy",   points: 19, isCurrentUser: false),
        .init(rank: 3, name: "Dhrusha", points: 16, isCurrentUser: false),
        .init(rank: 4, name: "You",     points: 14, isCurrentUser: true),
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
