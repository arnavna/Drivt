import Foundation
import Combine

@MainActor
final class ChallengeViewModel: ObservableObject {
    @Published var activeChallenge: Challenge?
    @Published var userProgress: ChallengeProgress?
    @Published var latestSubmission: Spot?
    @Published var isLoading = false
    @Published var errorMessage: String?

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
        // Best-effort activity rows — a failed feed write shouldn't surface as an error.
        try? await activityService.logCarSpotted(carSpotID: spot.id)
        try? await activityService.logGameProgress()

        latestSubmission = spot
        // Re-fetch from DB so the count is authoritative.
        let updated = try await challengeService.fetchUserProgress(for: challenge)
        userProgress = updated
        return spot
    }

    // MARK: - Computed views

    /// Shapes challenge + progress into the struct NowPlayingCard expects.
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

    /// Shapes challenge + progress into the struct ChallengeCard (Home) expects.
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
