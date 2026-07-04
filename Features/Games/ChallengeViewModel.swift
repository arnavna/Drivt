import Foundation
import Combine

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

    // MARK: - Load

    func loadActiveChallenge() async {
        isLoading = true
        errorMessage = nil
        do {
            let challenge = try await challengeService.fetchActiveChallenge()
            activeChallenge = challenge
            if let challenge {
                let progress = try await challengeService.fetchUserProgress(for: challenge)
                userProgress = progress
                latestSubmission = progress.latestSpot
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
        // Leaderboard runs after so activeChallenge is already resolved.
        await loadLeaderboard()
    }

    /// Fetches ranked leaderboard for the active challenge, or the most recently
    /// ended one if no challenge is live. Read-only — the app never writes ranks.
    func loadLeaderboard() async {
        isLoadingLeaderboard = true
        leaderboardError = nil
        do {
            let myID = try await supabase.auth.session.user.id

            // Prefer active challenge; fall back to most recently ended.
            let target: Challenge?
            if let active = activeChallenge {
                target = active
            } else {
                target = try await challengeService.fetchMostRecentChallenge()
            }

            guard let challenge = target else {
                leaderboardEntries = []
                isLoadingLeaderboard = false
                return
            }

            let rows = try await challengeService.fetchLeaderboard(for: challenge.id)
            leaderboardEntries = rows.map { row in
                LeaderboardEntry(
                    rank: row.rank,
                    name: row.userID == myID ? "You" : row.displayName,
                    spots: row.spotCount,
                    isCurrentUser: row.userID == myID
                )
            }
        } catch {
            leaderboardError = error.localizedDescription
        }
        isLoadingLeaderboard = false
    }

    // MARK: - Submit

    /// Submit a spot directly tied to the active challenge.
    /// Progress is always re-fetched from the backend after write — local count is never trusted.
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
