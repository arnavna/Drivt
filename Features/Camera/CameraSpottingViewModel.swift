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
    @Published private(set) var uploadedImageURL: String?

    @Published var year = ""
    @Published var make = ""
    @Published var model = ""
    @Published var color = ""
    @Published var trim = ""
    @Published var caption = ""
    @Published var locationLabel = ""

    @Published var errorMessage: String?
    @Published var blockMessage: String?

    private var latitude: Double?
    private var longitude: Double?

    private let recognitionService = CarRecognitionService()
    private let locationService = LocationService()
    private let storageService = StorageService()
    private let spotService = SpotService()
    private let activityService = ActivityService()
    private let notificationService = NotificationService()

    var canSubmit: Bool {
        !make.trimmingCharacters(in: .whitespaces).isEmpty
            && !model.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// Kicks off blur → upload → recognize → confirm once the user takes a photo.
    func didCapture(_ image: UIImage) {
        Task { await processCapturedImage(image) }
    }

    private func processCapturedImage(_ image: UIImage) async {
        stage = .processing("Blurring plate…")
        let processed = await LicensePlateBlurService.blurLicensePlateIfPossible(image)
        processedImage = processed

        stage = .processing("Uploading photo…")
        let imageURL: String
        do {
            imageURL = try await storageService.upload(
                processed, to: .spotImages, filename: "\(UUID().uuidString).jpg"
            )
            uploadedImageURL = imageURL
        } catch {
            errorMessage = error.localizedDescription
            stage = .idle
            return
        }

        stage = .processing("Recognizing car…")
        do {
            let result = try await recognitionService.recognize(imageUrl: imageURL)
            applyRecognition(result)
        } catch {
            // Recognition is best-effort — the user can always fill the form
            // in manually, so a failure here shouldn't block the flow.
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
        blockMessage = nil
        stage = .idle
    }

    func submit() {
        guard canSubmit, let imageURL = uploadedImageURL else { return }
        blockMessage = nil

        if let aiResult, CarRecognitionService.conflicts(aiResult: aiResult, userMake: make, userModel: model) {
            blockMessage = "That doesn't seem to match the photo. Retake the photo or use the AI suggestion."
            return
        }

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
                    note: trimmedCaption.isEmpty ? nil : trimmedCaption
                )

                // Best-effort side effects — a spot the user can already see
                // in their Garage shouldn't be reported as "failed" just
                // because the feed/notification write hiccuped.
                try? await activityService.logCarSpotted(carSpotID: spot.id)
                try? await notificationService.notifyFriendsOfSpot(carSpotID: spot.id)

                stage = .success
            } catch {
                errorMessage = error.localizedDescription
                stage = .confirming
            }
        }
    }
}
