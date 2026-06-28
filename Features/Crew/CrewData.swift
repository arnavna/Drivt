import Foundation

struct FriendSuggestion: Identifiable {
    let id = UUID()
    let name: String
    let mutualFriends: Int
    let carLabel: String
}

struct CrewGroup: Identifiable {
    let id = UUID()
    let name: String
    let memberCount: Int
    let lastActivity: String
}

struct NearbyActivityItem: Identifiable {
    let id = UUID()
    let userName: String
    let action: String
    let location: String
    let timeAgo: String
    let spotCount: Int?
}

enum CrewData {
    static let friendSuggestions: [FriendSuggestion] = [
        .init(name: "Rohan",   mutualFriends: 3, carLabel: "Mazda MX-5"),
        .init(name: "Declan",  mutualFriends: 5, carLabel: "Civic Si"),
        .init(name: "Arnav",   mutualFriends: 2, carLabel: "WRX"),
        .init(name: "Heacy",   mutualFriends: 4, carLabel: "Golf GTI"),
        .init(name: "Dhrusha", mutualFriends: 1, carLabel: "Crosstrek"),
        .init(name: "Savar",   mutualFriends: 2, carLabel: "BMW M3"),
    ]

    static let groups: [CrewGroup] = [
        .init(name: "Olney Drivers", memberCount: 8,  lastActivity: "Declan spotted a GT3 near Norbeck"),
        .init(name: "UMD Cars",      memberCount: 14, lastActivity: "Dev logged a 12-mi drive"),
        .init(name: "Sunday Cruise", memberCount: 5,  lastActivity: "Savar added a WRX to his garage"),
        .init(name: "Backroads",     memberCount: 3,  lastActivity: "Rohan spotted a Supra near the ICC"),
    ]

    static let nearbyActivity: [NearbyActivityItem] = [
        .init(userName: "Declan", action: "spotted a Civic Si",   location: "Georgia Ave", timeAgo: "4m ago",  spotCount: 108),
        .init(userName: "Dev",    action: "logged a 12-mi drive", location: "Rockville",   timeAgo: "18m ago", spotCount: 97),
        .init(userName: "Rohan",  action: "spotted a 911 GT3",    location: "Norbeck",     timeAgo: "1h ago",  spotCount: nil),
    ]
}
