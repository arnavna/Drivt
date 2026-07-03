import Foundation

@MainActor
final class HomeViewModel: ObservableObject {
    @Published var friendActivities: [ActivityItem] = []
    @Published var isLoading = false
    @Published var errorMessage: String?

    private let service = ActivityService()

    func loadHomeFeed() async {
        isLoading = true
        errorMessage = nil
        do {
            let entries = try await service.fetchHomeFeed()
            friendActivities = entries.compactMap { toItem($0) }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    func refresh() async {
        await loadHomeFeed()
    }

    // MARK: - Mapping

    private func toItem(_ entry: ActivityFeedEntry) -> ActivityItem? {
        let name = entry.actor?.label ?? "Someone"
        let time = entry.createdAt.relativeLabel()

        switch entry.type {
        case .carSpotted:
            guard let spot = entry.spot else { return nil }
            return ActivityItem(
                person: name,
                kind: .spot,
                action: "spotted a \(spot.make) \(spot.model)",
                place: spot.locationLabel ?? "nearby",
                timeAgo: time
            )
        case .carAdded:
            guard let car = entry.car else { return nil }
            return ActivityItem(
                person: name,
                kind: .garage,
                action: "added a \(car.display) to their garage",
                place: "",
                timeAgo: time
            )
        case .driveLogged:
            let miles: String
            if let d = entry.drive?.distanceMiles { miles = "\(Int(d))-mi" }
            else { miles = "a" }
            return ActivityItem(
                person: name,
                kind: .drive,
                action: "logged a \(miles) drive",
                place: "",
                timeAgo: time
            )
        case .friendAccepted:
            return ActivityItem(person: name, kind: .social,
                                action: "joined Apex", place: "", timeAgo: time)
        case .gameWon:
            return ActivityItem(person: name, kind: .game,
                                action: "won a car spotting game", place: "", timeAgo: time)
        case .gameProgress:
            return ActivityItem(person: name, kind: .game,
                                action: "is leading the challenge", place: "", timeAgo: time)
        }
    }
}

// MARK: - Date helper (local)

private extension Date {
    func relativeLabel() -> String {
        let s = -timeIntervalSinceNow
        if s < 60     { return "Just now" }
        if s < 3600   { return "\(Int(s / 60))m" }
        if s < 86400  { return "\(Int(s / 3600))h" }
        if s < 172800 { return "Yesterday" }
        return "\(Int(s / 86400))d"
    }
}
