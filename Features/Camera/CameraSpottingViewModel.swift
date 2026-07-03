import Foundation
import UIKit
import Combine

@MainActor
final class CameraSpottingViewModel: ObservableObject {
    enum Stage: Equatable {
        case idle
        case processing(String)
        case confirming
        case success
    }

    @Published private(set) var stage: Stage = .idle
    @Published private(set) var processedImage: UIImage?
    @Published private(set) var aiResult: CarRecognitionResult?

    @Published var year = ""
    @Published var make = ""
    @Published var model = ""
    @Published var caption = ""
    @Published var locationLabel = ""

    @Published var errorMessage: String?
    @Published var blockMessage: String?

    private var latitude: Double?
    private var longitude: Double?

    private let recognitionService = CarRecognitionService()
    private let locationService    = LocationService()
    private let storageService     = StorageService()
    private let spotService        = SpotService()
    private let activityService    = ActivityService()
    private let notificationService = NotificationService()
    private let challengeService   = ChallengeService()

    // Populated at init so the camera submit can tag the spot to the active challenge.
    private var activeChallengeID: UUID?

    var canSubmit: Bool {
        !make.trimmingCharacters(in: .whitespaces).isEmpty
            && !model.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// Call once when the camera screen appears so the active challenge ID is
    /// ready by the time the user hits Submit.
    func fetchActiveChallenge() async {
        activeChallengeID = (try? await challengeService.fetchActiveChallenge())?.id
    }

    /// Kicks off blur → recognize → confirm once the user takes a photo.
    func didCapture(_ image: UIImage) {
        Task { await processCapturedImage(image) }
    }

    private func processCapturedImage(_ image: UIImage) async {
        stage = .processing("Blurring plate…")
        let processed = await LicensePlateBlurService.blurLicensePlateIfPossible(image)
        processedImage = processed

        stage = .processing("Recognizing car…")
        let result = await recognitionService.recognize(processed)
        aiResult = result
        if let result {
            year = result.year.map(String.init) ?? ""
            make = result.make
            model = result.model
        }

        // Location isn't needed until submit — resolve it in the background
        // so a slow GPS fix never blocks the confirmation screen.
        Task { [weak self] in
            guard let self else { return }
            let vague = await locationService.currentVagueLocation()
            self.locationLabel = vague.label
            self.latitude = vague.latitude
            self.longitude = vague.longitude
        }

        stage = .confirming
    }

    /// Back to the capture state — used by both the explicit "Retake"
    /// button and "Spot another" after a successful post.
    func retake() {
        processedImage = nil
        aiResult = nil
        year = ""; make = ""; model = ""; caption = ""; locationLabel = ""
        latitude = nil; longitude = nil
        errorMessage = nil
        blockMessage = nil
        stage = .idle
    }

    func submit() {
        guard canSubmit, let processedImage else { return }
        blockMessage = nil

        if let aiResult, CarRecognitionService.conflicts(aiResult: aiResult, userMake: make, userModel: model) {
            blockMessage = "That doesn't seem to match the photo. Retake the photo or use the AI suggestion."
            return
        }

        Task {
            do {
                stage = .processing("Uploading photo…")
                let imageURL = try await storageService.upload(
                    processedImage, to: .spotImages, filename: "\(UUID().uuidString).jpg"
                )

                stage = .processing("Posting spot…")
                let trimmedCaption = caption.trimmingCharacters(in: .whitespacesAndNewlines)
                let trimmedLocation = locationLabel.trimmingCharacters(in: .whitespaces)
                let spot = try await spotService.createSpot(
                    make: make.trimmingCharacters(in: .whitespaces),
                    model: model.trimmingCharacters(in: .whitespaces),
                    year: Int(year.trimmingCharacters(in: .whitespaces)),
                    imageURL: imageURL,
                    latitude: latitude,
                    longitude: longitude,
                    locationLabel: trimmedLocation.isEmpty ? "Unknown area" : trimmedLocation,
                    note: trimmedCaption.isEmpty ? nil : trimmedCaption,
                    challengeID: activeChallengeID
                )

                // Best-effort side effects — a spot the user can already see
                // in their Garage shouldn't be reported as "failed" just
                // because the feed/notification write hiccuped.
                try? await activityService.logCarSpotted(carSpotID: spot.id)
                if activeChallengeID != nil {
                    try? await activityService.logGameProgress()
                }
                try? await notificationService.notifyFriendsOfSpot(carSpotID: spot.id)

                stage = .success
            } catch {
                errorMessage = error.localizedDescription
                stage = .confirming
            }
        }
    }
}
