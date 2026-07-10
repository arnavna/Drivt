import Foundation
import Realtime
import Combine
import Supabase

@MainActor
final class HomeViewModel: ObservableObject {
    @Published var friendActivities: [ActivityItem] = []
    /// The signed-in user's most recently created active Spot Race game, if
    /// any — drives the Home game banner's Live state. `nil` means the
    /// banner falls back to its Empty state (see `HomeGameBannerView`).
    @Published private(set) var activeGame: Game?
    /// Top rows of `activeGame`'s leaderboard, already mapped to the shape
    /// `LeaderboardRow`/`LeaderboardCard` render — same mapping
    /// `GamesViewModel.asLeaderboardEntries` uses for the Games tab.
    @Published private(set) var activeGameLeaderboard: [LeaderboardEntry] = []
    /// The signed-in user's own profile — powers the header avatar. `nil`
    /// while loading or on a load failure (avatar falls back to a plain
    /// placeholder, never a fake name/initial).
    @Published private(set) var profile: Profile?
    /// The user's daily driver, resolved from `profile.dailyDriverCarID`
    /// against their owned cars. `nil` means no daily driver is set (or
    /// the lookup failed) — `HomeView` hides the strip entirely rather
    /// than showing a placeholder car.
    @Published private(set) var dailyDriverCar: GarageCar?
    @Published var isLoading = false
    @Published var errorMessage: String?

    private let activityService  = ActivityService()
    private let userService      = UserService()
    private let garageService    = GarageService()
    private let gameService      = GameService()

    private var activitiesChannel: RealtimeChannelV2?

    /// The in-flight `loadHomeFeed()` call, if any — cancelled before a new one
    /// starts so `.task` (on appear), pull-to-refresh, and the realtime callback
    /// racing each other can't interleave and overwrite state out of order.
    private var loadTask: Task<Void, Never>?

    deinit {
        if let channel = activitiesChannel {
            Task { await supabase.removeChannel(channel) }
        }
    }

    // MARK: - Lifecycle (called by HomeView)

    func start() async {
        await loadHomeFeed()
        await subscribeToActivities()
    }

    func stop() async {
        guard let channel = activitiesChannel else { return }
        await supabase.removeChannel(channel)
        activitiesChannel = nil
    }

    // MARK: - Load

    func loadHomeFeed() async {
        loadTask?.cancel()
        let task = Task { [weak self] in
            guard let self else { return }
            await self.performLoadHomeFeed()
        }
        loadTask = task
        await task.value
    }

    private func performLoadHomeFeed() async {
        isLoading = true
        defer { isLoading = false }
        await runCatchingCancellation {
            async let feedTask      = activityService.fetchHomeFeed()
            async let profileTask   = userService.fetchProfile()
            // Best-effort — the daily-driver strip is secondary to the feed
            // itself, so a hiccup here shouldn't fail the whole Home load.
            async let carsTask: [GarageCar] = (try? await garageService.fetchCars()) ?? []
            // Best-effort, same reasoning — the game banner falls back to
            // its Empty state rather than failing the whole Home load.
            async let gamesTask: [Game] = (try? await gameService.fetchActiveGamesForCurrentUser()) ?? []

            let (entries, profile, cars, games) = try await (feedTask, profileTask, carsTask, gamesTask)
            try Task.checkCancellation()
            friendActivities = entries.compactMap { toItem($0) }
            self.profile = profile
            dailyDriverCar = cars.first { $0.id == profile.dailyDriverCarID }

            // Most recently created active game — same "featured" pick
            // `GamesViewModel.featuredGame` uses (fetch is already newest-first).
            activeGame = games.first
            if let activeGame {
                let leaderboard = (try? await gameService.fetchGameLeaderboard(gameID: activeGame.id)) ?? []
                activeGameLeaderboard = leaderboard.enumerated().map { index, entry in
                    LeaderboardEntry(
                        rank: index + 1,
                        name: entry.userID == profile.id ? "You" : entry.displayLabel,
                        spots: entry.qualifyingSpotCount,
                        isCurrentUser: entry.userID == profile.id,
                        userID: entry.userID
                    )
                }
            } else {
                activeGameLeaderboard = []
            }
            errorMessage = nil
        } onError: { message in
            self.errorMessage = message
        }
    }

    func refresh() async {
        await loadHomeFeed()
    }

    // MARK: - Realtime

    private func subscribeToActivities() async {
        guard let myID = try? await supabase.auth.session.user.id else { return }

        let channel = activityService.makeActivitiesChannel(userID: myID) {
            Task { @MainActor [weak self] in
                guard let self, !self.isLoading else { return }
                await self.loadHomeFeed()
            }
        }

        await channel.subscribe()
        activitiesChannel = channel
    }

    // MARK: - Mapping

    private func toItem(_ entry: ActivityFeedEntry) -> ActivityItem? {
        let name = entry.actor?.label ?? "Someone"
        let avatarURL = entry.actor?.avatarURL
        let time = entry.createdAt.relativeLabel()

        switch entry.type {
        case .carSpotted:
            guard let spot = entry.spot else { return nil }
            // Only show the (already-vague, never-exact) location if the
            // actor has opted in via Settings → Activity location.
            let showsLocation = entry.actor?.activityLocationEnabled == true
            return ActivityItem(
                actorID: entry.actorID,
                person: name,
                avatarURL: avatarURL,
                kind: .spot,
                action: "spotted a \(spot.make) \(spot.model)",
                place: showsLocation ? (spot.locationLabel ?? "nearby") : "",
                timeAgo: time
            )
        case .carAdded:
            guard let car = entry.car else { return nil }
            let toGarage = car.carType == .dream ? "added a \(car.display) to their dream garage"
                                                  : "added a \(car.display) to their garage"
            return ActivityItem(
                actorID: entry.actorID,
                person: name,
                avatarURL: avatarURL,
                kind: .garage,
                action: toGarage,
                place: "",
                timeAgo: time,
                carRef: ActivityCarRef(
                    id: car.id, make: car.make, model: car.model, year: car.year,
                    color: car.color, nickname: car.nickname, imageURL: car.imageURL,
                    carType: car.carType
                )
            )
        case .driveLogged:
            let miles: String
            if let d = entry.drive?.distanceMiles { miles = "\(Int(d))-mi" }
            else { miles = "a" }
            return ActivityItem(
                actorID: entry.actorID,
                person: name,
                avatarURL: avatarURL,
                kind: .drive,
                action: "logged a \(miles) drive",
                place: "",
                timeAgo: time
            )
        case .friendAccepted:
            return ActivityItem(actorID: entry.actorID, person: name, avatarURL: avatarURL, kind: .social,
                                action: "joined Apex", place: "", timeAgo: time)
        case .gameWon:
            return ActivityItem(actorID: entry.actorID, person: name, avatarURL: avatarURL, kind: .game,
                                action: "won a car spotting game", place: "", timeAgo: time)
        case .gameProgress:
            return ActivityItem(actorID: entry.actorID, person: name, avatarURL: avatarURL, kind: .game,
                                action: "is leading the challenge", place: "", timeAgo: time)
        case .modificationAdded:
            guard let mod = entry.modification, let car = mod.car else { return nil }
            return ActivityItem(
                person: name,
                kind: .garage,
                action: "added \(mod.type.displayName.lowercased()) to their \(car.display)",
                place: "",
                timeAgo: time,
                carRef: ActivityCarRef(
                    id: car.id, make: car.make, model: car.model, year: car.year,
                    color: car.color, nickname: car.nickname, imageURL: car.imageURL,
                    carType: car.carType
                )
            )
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
