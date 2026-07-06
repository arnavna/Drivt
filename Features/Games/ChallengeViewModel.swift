import Foundation
import Combine
import Realtime
import Supabase

@MainActor
final class ChallengeViewModel: ObservableObject {
    @Published var activeChallenge: Challenge?
    @Published var userProgress: ChallengeProgress?
    @Published var latestSubmission: Spot?
    @Published var isLoading = false
    @Published var errorMessage: String?

    @Published var leaderboardEntries: [LeaderboardEntry] = []
    @Published var isLoadingLeaderboard = false
    @Published var leaderboardError: String?

    private let challengeService = ChallengeService()
    private let activityService  = ActivityService()

    private var spotsChannel: RealtimeChannelV2?

    /// In-flight `loadActiveChallenge()` / `loadLeaderboard()` calls — cancelled
    /// before a new one starts. `loadLeaderboard()` in particular is triggered
    /// from three places (initial load, the realtime spots callback, and
    /// `submitChallengeSpot()`) that can otherwise race and interleave.
    private var loadTask: Task<Void, Never>?
    private var leaderboardTask: Task<Void, Never>?

    deinit {
        if let channel = spotsChannel {
            Task { await supabase.removeChannel(channel) }
        }
    }

    // MARK: - Lifecycle (called by GamesView)

    func start() async {
        await loadActiveChallenge()
        if let challenge = activeChallenge {
            await subscribeToSpots(challengeID: challenge.id)
        }
    }

    func stop() async {
        guard let channel = spotsChannel else { return }
        await supabase.removeChannel(channel)
        spotsChannel = nil
    }

    // MARK: - Load

    func loadActiveChallenge() async {
        loadTask?.cancel()
        let task = Task { [weak self] in
            guard let self else { return }
            await self.performLoadActiveChallenge()
        }
        loadTask = task
        await task.value
    }

    private func performLoadActiveChallenge() async {
        isLoading = true
        defer { isLoading = false }
        await runCatchingCancellation {
            let challenge = try await challengeService.fetchActiveChallenge()
            activeChallenge = challenge
            if let challenge {
                let progress = try await challengeService.fetchUserProgress(for: challenge)
                userProgress = progress
                latestSubmission = progress.latestSpot
            }
            errorMessage = nil
        } onError: { message in
            self.errorMessage = message
        }
        await loadLeaderboard()
    }

    func loadLeaderboard() async {
        leaderboardTask?.cancel()
        let task = Task { [weak self] in
            guard let self else { return }
            await self.performLoadLeaderboard()
        }
        leaderboardTask = task
        await task.value
    }

    private func performLoadLeaderboard() async {
        isLoadingLeaderboard = true
        defer { isLoadingLeaderboard = false }
        await runCatchingCancellation {
            let myID = try await supabase.auth.session.user.id

            let target: Challenge?
            if let active = activeChallenge {
                target = active
            } else {
                target = try await challengeService.fetchMostRecentChallenge()
            }

            guard let challenge = target else {
                leaderboardEntries = []
                leaderboardError = nil
                return
            }

            let rows = try await challengeService.fetchLeaderboard(for: challenge.id)
            leaderboardEntries = rows.map { row in
                LeaderboardEntry(
                    rank: row.rank,
                    name: row.userID == myID ? "You" : row.displayName,
                    spots: row.spotCount,
                    isCurrentUser: row.userID == myID,
                    userID: row.userID
                )
            }
            leaderboardError = nil
        } onError: { message in
            self.leaderboardError = message
        }
    }

    // MARK: - Submit

    @discardableResult
    func submitChallengeSpot(
        make: String,
        model: String,
        year: Int? = nil,
        imageURL: String? = nil,
        latitude: Double? = nil,
        longitude: Double? = nil,
        locationLabel: String? = nil,
        note: String? = nil
    ) async throws -> Spot {
        guard let challenge = activeChallenge else {
            throw ChallengeError.noActiveChallenge
        }
        guard !challenge.isExpired else {
            throw ChallengeError.challengeExpired
        }
        let spot = try await challengeService.submitSpot(
            make: make, model: model, year: year,
            imageURL: imageURL,
            latitude: latitude, longitude: longitude,
            locationLabel: locationLabel, note: note,
            challengeID: challenge.id
        )
        try? await activityService.logCarSpotted(carSpotID: spot.id)
        try? await activityService.logGameProgress()

        latestSubmission = spot
        let updated = try await challengeService.fetchUserProgress(for: challenge)
        userProgress = updated
        await loadLeaderboard()
        return spot
    }

    // MARK: - Realtime

    private func subscribeToSpots(challengeID: UUID) async {
        let channel = challengeService.makeSpotsChannel(challengeID: challengeID) {
            // A new spot was submitted for the active challenge by any user.
            // Re-fetch progress (for current user) and leaderboard (all users).
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let challenge = self.activeChallenge, !self.isLoading {
                    if let progress = try? await self.challengeService.fetchUserProgress(for: challenge) {
                        self.userProgress = progress
                        self.latestSubmission = progress.latestSpot
                    }
                }
                if !self.isLoadingLeaderboard {
                    await self.loadLeaderboard()
                }
            }
        }

        await channel.subscribe()
        spotsChannel = channel
    }

    // MARK: - Computed for NowPlayingCard

    var asActiveGame: ActiveGame? {
        guard let challenge = activeChallenge, !challenge.isExpired else { return nil }
        let progress = userProgress
        let latest   = latestSubmission

        let recentCar: SpottedCar
        if let s = latest {
            recentCar = SpottedCar(
                year: s.year.map(String.init) ?? "",
                make: s.make,
                model: s.model,
                spottedBy: "You",
                location: "near \(s.displayLocation)"
            )
        } else {
            recentCar = SpottedCar(year: "", make: "No spots yet", model: "",
                                   spottedBy: "", location: "Spot a car to get on the board")
        }

        return ActiveGame(
            title: challenge.title,
            group: "All Players",
            timeLeft: challenge.timeLeftLabel,
            carsSpotted: progress?.spotCount ?? 0,
            carsTotal: challenge.effectiveGoal,
            recentCar: recentCar,
            mediaCount: max(1, progress?.spotCount ?? 0)
        )
    }

    // MARK: - Computed for ChallengeCard (Home)

    var asHomeChallenge: HomeChallenge? {
        guard let challenge = activeChallenge else { return nil }
        return HomeChallenge(
            title: challenge.title,
            progress: userProgress?.spotCount ?? 0,
            total: challenge.effectiveGoal,
            endsIn: challenge.timeLeftLabel
        )
    }
}

enum ChallengeError: LocalizedError {
    case noActiveChallenge
    case challengeExpired

    var errorDescription: String? {
        switch self {
        case .noActiveChallenge: return "No active challenge right now. Check back soon."
        case .challengeExpired:  return "This challenge has already ended."
        }
    }
}
