import Foundation
import UIKit
import Combine

@MainActor
final class CameraSpottingViewModel: ObservableObject {
    enum Stage: Equatable {
        case idle
        case processing(String)
        case cropping
        case confirming
        case success
    }

    @Published private(set) var stage: Stage = .idle
    @Published private(set) var processedImage: UIImage?
    @Published private(set) var aiResult: CarRecognitionResult?
    @Published private(set) var uploadedImageURL: String?

    @Published var year = ""
    @Published var make = ""
    @Published var model = ""
    @Published var color = ""
    @Published var trim = ""
    @Published var caption = ""
    @Published var locationLabel = ""

    @Published var errorMessage: String?
    /// One-shot trigger for the blocking "That entry doesn't match…" alert —
    /// fires when `requiresRetake` transitions to true (see
    /// `CarConfirmationView`'s `onChange`). `requiresRetake` itself stays
    /// live the whole time so Post Spot stays disabled even after the
    /// alert is dismissed.
    @Published var isShowingRetakeAlert = false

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

    /// Why (if at all) the current photo + fields need a retake instead of
    /// being postable — a toy/model/screen photo, no car at all, or a
    /// high-confidence AI identification the user edited into something
    /// implausible. `nil` means no retake is required.
    var mismatchReason: String? {
        CarRecognitionService.requiredRetakeReason(aiResult: aiResult, userMake: make, userModel: model)
    }

    /// When true, Post Spot is disabled and the confirmation screen shows
    /// a blocking "retake required" state — this photo cannot be submitted
    /// as-is, for points or otherwise, until the user either fixes their
    /// entry back to something the photo supports or takes a new photo.
    var requiresRetake: Bool { mismatchReason != nil }

    /// The verification status that will actually be persisted with this
    /// spot. Mirrors the AI's own result — any high-confidence mismatch is
    /// handled upstream by `requiresRetake` blocking the submission
    /// entirely, so by the time this is read it's never a disguised
    /// conflict. No AI result at all (recognition failed, or hasn't run)
    /// is `.manual`.
    var effectiveVerificationStatus: SpotVerificationStatus {
        aiResult?.verificationStatus ?? .manual
    }

    /// Whether submitting right now would earn game points.
    var earnsPoints: Bool {
        guard let aiResult, effectiveVerificationStatus == .verified else { return false }
        return aiResult.confidence >= aiResult.pointsConfidenceThreshold
    }

    /// Call once when the camera screen appears so the active challenge ID is
    /// ready by the time the user hits Submit.
    func fetchActiveChallenge() async {
        activeChallengeID = (try? await challengeService.fetchActiveChallenge())?.id
    }

    /// Kicks off blur → crop → upload → recognize → confirm once the user takes a photo.
    func didCapture(_ image: UIImage) {
        Task { await processCapturedImage(image) }
    }

    private func processCapturedImage(_ image: UIImage) async {
        stage = .processing("Blurring plate…")
        let processed = await LicensePlateBlurService.blurLicensePlateIfPossible(image)
        processedImage = processed
        stage = .cropping
    }

    /// Called once the user confirms (or skips) the crop step. `selection`
    /// is the cropped car region, or `nil` if they chose to use the whole
    /// photo — either way, only this image is sent for recognition; the
    /// full processed photo is always what gets uploaded and displayed.
    func confirmCrop(_ selection: UIImage?) {
        guard let processedImage else { return }
        let recognitionImage = selection ?? processedImage
        Task { await uploadAndRecognize(fullImage: processedImage, recognitionImage: recognitionImage) }
    }

    private func uploadAndRecognize(fullImage: UIImage, recognitionImage: UIImage) async {
        stage = .processing("Uploading photo…")
        let imageURL: String
        do {
            imageURL = try await storageService.upload(
                fullImage, to: .spotImages, filename: "\(UUID().uuidString).jpg"
            )
            uploadedImageURL = imageURL
        } catch {
            errorMessage = error.localizedDescription
            stage = .idle
            return
        }

        stage = .processing("Recognizing car…")
        do {
            let result = try await recognitionService.recognize(image: recognitionImage)
            applyRecognition(result)
        } catch {
            // Recognition is best-effort — the user can always fill the form
            // in manually, so a failure here shouldn't block the flow. With
            // no AI result, the spot is treated as manual (no points).
            aiResult = nil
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

    /// Prefills the form from the AI guess. Make/model/color always prefill;
    /// year/trim only prefill when the model was confident enough about them.
    private func applyRecognition(_ result: CarRecognitionResult) {
        aiResult = result
        make = result.make
        model = result.model
        color = result.color

        if let year = result.year,
           let yearConfidence = result.yearConfidence,
           yearConfidence >= CarRecognitionResult.optionalFieldConfidenceThreshold {
            self.year = String(year)
        }
        if let trim = result.trim,
           let trimConfidence = result.trimConfidence,
           trimConfidence >= CarRecognitionResult.optionalFieldConfidenceThreshold {
            self.trim = trim
        }
    }

    /// Back to the capture state — used by both the explicit "Retake"
    /// button and "Spot another" after a successful post.
    func retake() {
        processedImage = nil
        aiResult = nil
        uploadedImageURL = nil
        year = ""; make = ""; model = ""; color = ""; trim = ""; caption = ""; locationLabel = ""
        latitude = nil; longitude = nil
        errorMessage = nil
        isShowingRetakeAlert = false
        stage = .idle
    }

    func submit() {
        guard canSubmit, !requiresRetake, let imageURL = uploadedImageURL else { return }

        let verificationStatus = effectiveVerificationStatus
        let countsForPoints = earnsPoints
        let aiConfidence = aiResult?.confidence

        Task {
            do {
                stage = .processing("Posting spot…")
                let trimmedCaption = caption.trimmingCharacters(in: .whitespacesAndNewlines)
                let trimmedLocation = locationLabel.trimmingCharacters(in: .whitespaces)
                let trimmedColor = color.trimmingCharacters(in: .whitespaces)
                let trimmedTrim = trim.trimmingCharacters(in: .whitespaces)
                let spot = try await spotService.createSpot(
                    make: make.trimmingCharacters(in: .whitespaces),
                    model: model.trimmingCharacters(in: .whitespaces),
                    year: Int(year.trimmingCharacters(in: .whitespaces)),
                    color: trimmedColor.isEmpty ? nil : trimmedColor,
                    trim: trimmedTrim.isEmpty ? nil : trimmedTrim,
                    imageURL: imageURL,
                    latitude: latitude,
                    longitude: longitude,
                    locationLabel: trimmedLocation.isEmpty ? "Unknown area" : trimmedLocation,
                    note: trimmedCaption.isEmpty ? nil : trimmedCaption,
                    verificationStatus: verificationStatus.rawValue,
                    aiConfidence: aiConfidence,
                    countsForPoints: countsForPoints,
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
