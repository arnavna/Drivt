import Foundation
import UIKit
import Combine
import Supabase

/// One bonus line in the confirmation screen's point build-up preview
/// (e.g. "Image quality +15") — see `CameraSpottingViewModel.pointPreview`.
struct SpotPointPreviewLine: Identifiable, Equatable {
    let label: String
    let points: Int
    // Each bonus type appears at most once per breakdown, so the label
    // itself is a stable, sufficient identity — no need for a random UUID
    // that would churn every time `pointPreview` recomputes.
    var id: String { label }
}

/// Itemized preview of what this spot would award, for the confirmation
/// screen's point build-up animation only — never the value actually
/// submitted (see `pointPreview`'s doc comment). Each line is rounded
/// independently for a stable running total as the animation reveals
/// them one at a time; `submit()`'s real award is computed separately by
/// `SpotScoringService.calculateSpotPoints`, which rounds once at the end,
/// so the two totals can differ by a point or two — expected, since this
/// is decorative.
struct SpotPointPreview: Equatable {
    let basePoints: Int
    let bonusLines: [SpotPointPreviewLine]
    var totalPoints: Int { basePoints + bonusLines.reduce(0) { $0 + $1.points } }
}

@MainActor
final class CameraSpottingViewModel: ObservableObject {
    enum Stage: Equatable {
        case idle
        case processing(String)
        case cropping
        case confirming
        /// The network was unreachable, so the photo + whatever metadata is
        /// available was written to `SpotUploadQueue` instead of uploaded —
        /// see `saveOfflineDraft`. Shows a confirmation screen with an
        /// optional make/model entry (`offlineDraft`/`updateOfflineDraft`).
        case offlineSaved
        case success
    }

    @Published private(set) var stage: Stage = .idle
    @Published private(set) var processedImage: UIImage?
    @Published private(set) var aiResult: CarRecognitionResult?
    @Published private(set) var uploadedImageURL: String?
    /// The catalog entry (if any) the current AI result matches — resolved
    /// right after recognition (and re-resolved after a second pass, if
    /// one runs). Drives the tier-based confidence gate in
    /// `effectiveVerificationStatus`. Re-matched against the final
    /// user-confirmed fields at submit time — see `submit()`.
    @Published private(set) var matchedDefinition: CarDefinitionService.Match?
    /// On-device sharpness/exposure score for the recognition image (see
    /// `PhotoQualityAnalyzer`) — computed once per capture, before any
    /// network call. Replaces the AI's old self-reported
    /// `imageQualityScore` for both the second-pass gate and the
    /// points-bonus calculation; see `runSecondPassIfWarranted`/
    /// `pointBreakdown`.
    @Published private(set) var localQualityScore: Double?
    /// On-device (no AI) heuristic flag for "this looks like a photo of a
    /// screen showing a car" — see `ScreenPhotoDetector`. Computed once per
    /// capture, alongside plate blur. Never blocks submission (unlike
    /// `requiresRetake`) — it only zeroes out points, via `earnsPoints`;
    /// see `SpotScreenPhotoWarningBanner` for the soft-warning UI this
    /// drives on the confirmation screen.
    @Published private(set) var isLikelyScreenPhoto = false
    /// Whether, and by whom, this spot's matched car has already been
    /// claimed in the user's active Spot Race game — see
    /// `GameProgressService.claimStatus(forCarDefinitionID:)`. Purely
    /// informational, computed once recognition (including any second
    /// pass) settles: never blocks submission and doesn't affect
    /// `earnsPoints` — that's about this *spot's* own points, which are
    /// unaffected; this is specifically about whether *this game* will
    /// count it, mirrored (advisory only) from the authoritative
    /// server-side check at actual submit time. See
    /// `SpotAlreadyClaimedBanner` for the UI this drives — `.claimedByMe`
    /// vs. `.claimedByOther` picks different copy there.
    @Published private(set) var claimStatus: GameProgressService.ClaimStatus = .notClaimed
    /// Whether the signed-in user has never logged a spot matched to this
    /// car before — resolved as soon as `matchedDefinition` is final (see
    /// `SpotScoringService.isFirstTimeSpot`), so the confirmation screen
    /// can show a "new car" sticker before the user ever taps Post.
    /// Best-effort and purely informational here: `submit()` still runs
    /// its own authoritative check against the *final* re-matched
    /// definition for the actual points award, exactly as before.
    @Published private(set) var isFirstTimeSpot = false

    /// Set when `.offlineSaved` is reached — the draft `saveOfflineDraft`
    /// just wrote to `SpotUploadQueue`. The confirmation screen reads this
    /// for its optional make/model entry and writes back via
    /// `updateOfflineDraft`; the queue itself uploads it later, unmodified
    /// otherwise, once connectivity returns.
    @Published private(set) var offlineDraft: DraftSpot?

    /// True from the moment `reviewOfflineDraft` hands a queued draft into
    /// this view model until that draft either posts or the user backs out
    /// — distinguishes "reviewing a queued draft" from an ordinary fresh
    /// capture so `submit()` knows to return straight to the live lens
    /// afterward (see `submit()`) instead of resting on the success screen
    /// waiting for a "Spot another" tap. One review at a time, deliberately
    /// not a carousel — the user comes back to Notification Center
    /// themselves for the next queued draft, whenever they're ready.
    private var isReviewingQueuedDraft = false

    @Published var year = ""
    @Published var make = ""
    @Published var model = ""
    @Published var color = ""
    @Published var trim = ""
    @Published var caption = ""
    @Published var locationLabel = ""

    /// Options for the make searchable picker — starts as just the static
    /// supplemental list so the field is usable immediately, then gets the
    /// live `car_definitions` makes merged in once `loadMakeOptions()`
    /// resolves (see `CameraSpottingView`'s `.task`).
    @Published private(set) var makeOptions: [String] = CarCatalog.mergedMakes(catalogMakes: [])
    /// No DB source for color — always this static list.
    let colorOptions: [String] = CarCatalog.colors

    /// All known make/model pairs from the live catalog, loaded once (see
    /// `loadMakeModelPairs()`/`CameraSpottingView`'s `.task`). Backs
    /// `modelOptions` — same source `GarageCarEditorView` uses for its
    /// model picker.
    private var makeModelPairs: [(make: String, model: String)] = []

    /// Model options for the currently entered make, for the Model
    /// searchable picker. Empty (falls back to free-typed entry in the UI)
    /// if the make hasn't matched anything in the catalog yet.
    var modelOptions: [String] { modelOptions(forMake: make) }

    /// Same lookup as `modelOptions`, parameterized on an arbitrary make
    /// rather than always `self.make` — used by `OfflineSpotSavedView`,
    /// whose make/model fields are local `@State`, independent of this
    /// view model's own `make`/`model` (the offline draft being annotated
    /// isn't the in-progress `submit()` flow's spot).
    func modelOptions(forMake make: String) -> [String] {
        guard !make.isEmpty else { return [] }
        let models = makeModelPairs
            .filter { $0.make.lowercased() == make.lowercased() }
            .map(\.model)
        return Array(Set(models)).sorted()
    }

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
    private let carDefinitionService = CarDefinitionService()
    private let scoringService     = SpotScoringService()
    private let locationService    = LocationService()
    private let storageService     = StorageService()
    private let spotService        = SpotService()
    private let activityService    = ActivityService()
    private let notificationService = NotificationService()
    private let challengeService   = ChallengeService()
    private let gameProgressService = GameProgressService()
    private let gameService        = GameService()
    private let userService        = UserService()
    private let spotUploadQueue    = SpotUploadQueue.shared

    // Populated at init so the camera submit can tag the spot to the active challenge.
    private var activeChallengeID: UUID?

    /// Fast-fail deadline for the spot photo upload — longer than
    /// `HomeViewModel.revalidationTimeout` since a full-resolution image is
    /// a much bigger payload than a JSON feed page, but still short enough
    /// to catch a dead-but-connected link before the user's stuck staring
    /// at the posting spinner. See `withTimeout`.
    private static let uploadTimeout: TimeInterval = 20

    /// The user's current spotting streak going into this spot (i.e. not
    /// counting this one — it hasn't been posted yet). Drives the streak
    /// sticker and the "Streak" line in the point build-up preview. See
    /// `loadCurrentStreak()`.
    @Published private(set) var currentStreak = 0

    /// Whether the signed-in user is currently a participant in any active
    /// Spot Race game — gates the point build-up animation, which per
    /// product direction should only appear when points actually matter
    /// (see `SpotScoringService`'s doc comment). See `checkActiveGameMembership()`.
    @Published private(set) var isInActiveGame = false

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
    /// spot. A "verified" AI result only stays "verified" if its
    /// confidence clears the *matched car's own rarity tier* bar (see
    /// `RarityTier.requiredConfidence`) — a rare/very_rare/ultra_rare
    /// claim needs more confidence than a common car does. This replaces
    /// the old hardcoded rare-make gate that used to live on
    /// `CarRecognitionResult`. No AI result at all (recognition failed, or
    /// hasn't run) is `.manual`. High-confidence mismatches are handled
    /// upstream by `requiresRetake` blocking submission entirely, so by
    /// the time this is read it's never a disguised conflict.
    var effectiveVerificationStatus: SpotVerificationStatus {
        guard let aiResult else { return .manual }
        guard aiResult.verificationStatus == .verified else { return aiResult.verificationStatus }

        let requiredConfidence = (matchedDefinition?.definition.rarityTier ?? .common).requiredConfidence
        return aiResult.confidence >= requiredConfidence ? .verified : .uncertain
    }

    /// Whether submitting right now would earn game points. A photo the
    /// on-device screen-photo heuristic flags never earns points, even if
    /// the AI itself came back verified — see `ScreenPhotoDetector`.
    var earnsPoints: Bool { effectiveVerificationStatus == .verified && !isLikelyScreenPhoto }

    /// Preview point breakdown for the confirmation screen's point
    /// build-up animation — `nil` when there's nothing to show (no points,
    /// no catalog match, or the user isn't in an active game; per product
    /// direction points only surface within a game — see
    /// `SpotScoringService`'s doc comment).
    ///
    /// Deliberately frozen from whatever `matchedDefinition`/`aiResult`
    /// already resolved to: editing Make/Model/Color/Year on this screen
    /// never changes `earnsPoints` (that's driven by the AI's own
    /// confidence, not the user-typed fields), so there is nothing here
    /// that needs recomputing as the user edits. `submit()` still performs
    /// its own independent, authoritative calculation against the final
    /// re-matched definition — this is a preview only.
    var pointPreview: SpotPointPreview? {
        guard isInActiveGame, earnsPoints, let match = matchedDefinition else { return nil }

        let basePoints = match.definition.basePoints
        let base = Double(basePoints)

        let isHighConfidenceExactModel = aiResult?.verificationStatus == .verified
            && (aiResult?.confidence ?? 0) >= CarRecognitionResult.highConfidenceThreshold
            && (match.quality == .exactWithTrim || match.quality == .makeModelYear)

        var lines: [SpotPointPreviewLine] = []
        if let localQualityScore {
            let points = Int((base * SpotScoringService.Bonus.maxPhotoQuality * min(1, max(0, localQualityScore))).rounded())
            if points > 0 { lines.append(SpotPointPreviewLine(label: "Image quality", points: points)) }
        }
        if isFirstTimeSpot {
            let points = Int((base * SpotScoringService.Bonus.firstTimeSpot).rounded())
            if points > 0 { lines.append(SpotPointPreviewLine(label: "First-time spot", points: points)) }
        }
        if isHighConfidenceExactModel {
            let points = Int((base * SpotScoringService.Bonus.highConfidenceExactModel).rounded())
            if points > 0 { lines.append(SpotPointPreviewLine(label: "Exact match", points: points)) }
        }
        let streakFraction = SpotScoringService.streakBonus(currentStreakLength: currentStreak)
        if streakFraction > 0 {
            let points = Int((base * streakFraction).rounded())
            if points > 0 { lines.append(SpotPointPreviewLine(label: "Streak bonus", points: points)) }
        }

        return SpotPointPreview(basePoints: basePoints, bonusLines: lines)
    }

    /// Call once when the camera screen appears so the active challenge ID is
    /// ready by the time the user hits Submit.
    func fetchActiveChallenge() async {
        activeChallengeID = (try? await challengeService.fetchActiveChallenge())?.id
    }

    /// Call once when the camera screen appears — best-effort, defaults to
    /// 0 (no streak sticker/line) on failure.
    func loadCurrentStreak() async {
        currentStreak = (try? await userService.fetchCurrentStreak()) ?? 0
    }

    /// Call once when the camera screen appears — best-effort, defaults to
    /// false (no point animation) on failure.
    func checkActiveGameMembership() async {
        isInActiveGame = ((try? await gameService.fetchActiveGamesForCurrentUser()) ?? []).isEmpty == false
    }

    /// Merges the live catalog's makes into `makeOptions`. Best-effort —
    /// on failure the static supplemental list (already set) still works.
    func loadMakeOptions() async {
        guard let catalogMakes = try? await carDefinitionService.fetchDistinctMakes() else { return }
        makeOptions = CarCatalog.mergedMakes(catalogMakes: catalogMakes)
    }

    /// Loads the make/model pairs `modelOptions` filters against.
    /// Best-effort — on failure Model just falls back to free-typed entry.
    func loadMakeModelPairs() async {
        guard let pairs = try? await carDefinitionService.fetchDistinctMakeModels() else { return }
        makeModelPairs = pairs
    }

    /// Kicks off blur → crop → upload → recognize → confirm once the user takes a photo.
    func didCapture(_ image: UIImage) {
        Task { await processCapturedImage(image) }
    }

    private func processCapturedImage(_ image: UIImage) async {
        debugLog("captured image size=\(Int(image.size.width))x\(Int(image.size.height)) orientation=\(image.imageOrientation.rawValue)")
        stage = .processing("Blurring plate…")
        let processed = await LicensePlateBlurService.blurLicensePlateIfPossible(image)
        debugLog("post-blur image size=\(Int(processed.size.width))x\(Int(processed.size.height))")
        processedImage = processed
        // Runs on the full, uncropped photo — same reasoning as sending the
        // AI a context image (see CarRecognitionService): a tight crop
        // would strip out the screen bezel/UI chrome this depends on.
        isLikelyScreenPhoto = await ScreenPhotoDetector.isLikelyScreenPhoto(processed)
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

    private func uploadAndRecognize(
        fullImage: UIImage, recognitionImage: UIImage, resolveLocation: Bool = true
    ) async {
        debugLog(
            "fullImage size=\(Int(fullImage.size.width))x\(Int(fullImage.size.height))" +
            " recognitionImage size=\(Int(recognitionImage.size.width))x\(Int(recognitionImage.size.height))" +
            " (cropped=\(recognitionImage !== fullImage))"
        )

        // Computed once, up front, on the original recognition image —
        // independent of whatever detail level ends up being sent, so it
        // can't be skewed by a cheap pass degrading its own input.
        localQualityScore = PhotoQualityAnalyzer.score(for: recognitionImage)
        debugLog("localQualityScore=\(localQualityScore.map { String(format: "%.2f", $0) } ?? "nil")")

        stage = .processing("Uploading photo…")

        guard NetworkMonitor.shared.isConnected else {
            debugLog("offline at upload time — saving draft locally")
            await saveOfflineDraft(fullImage: fullImage)
            return
        }

        let imageURL: String
        do {
            // A full-resolution photo needs more runway than the Home
            // feed's small JSON payloads (see `HomeViewModel.revalidationTimeout`),
            // but still needs a firm ceiling: a "dead-but-connected" link
            // (bars showing, 0 bytes actually moving) would otherwise ride
            // out URLSession's much longer default timeout with the user
            // stuck on the posting spinner the whole time.
            imageURL = try await withTimeout(seconds: Self.uploadTimeout) { [storageService] in
                try await storageService.upload(
                    fullImage, to: .spotImages, filename: "\(UUID().uuidString).jpg"
                )
            }
            uploadedImageURL = imageURL
            debugLog("upload succeeded, url=\(imageURL)")
        } catch is CancellationError {
            return
        } catch {
            debugLog("upload FAILED: \(error.localizedDescription)")
            // The connectivity guard above can race a path change mid-
            // request — a connection-shaped failure (timeout, host
            // unreachable, dropped mid-flight), OR this call's own
            // `withTimeout` firing on a dead-but-connected link, both get
            // the offline fallback instead of a dead-end error alert.
            // Anything else (e.g. a real storage/server error) surfaces
            // normally.
            if !NetworkMonitor.shared.isConnected
                || (error as? URLError)?.isConnectivityFailure == true
                || error is TimeoutError {
                await saveOfflineDraft(fullImage: fullImage)
                return
            }
            errorMessage = error.localizedDescription
            stage = .idle
            return
        }

        stage = .processing("Recognizing car…")
        // Only pass the full photo as verification context when cropping
        // actually happened — if the user kept the whole photo, it's the
        // same image as recognitionImage already, so sending it twice
        // would just double the request for no new signal.
        let contextImage = (recognitionImage !== fullImage) ? fullImage : nil
        let firstPassDetail = RecognitionConfig.firstPassDetail(for: localQualityScore)
        debugLog("firstPassDetail=\(firstPassDetail.rawValue) (localQualityScore=\(localQualityScore.map { String(format: "%.2f", $0) } ?? "nil"))")
        do {
            let result = try await recognitionService.recognize(
                image: recognitionImage, contextImage: contextImage, detail: firstPassDetail
            )
            applyRecognition(result)
            matchedDefinition = try? await carDefinitionService.findBestCarDefinitionMatch(for: result)
            logVerificationReasoning(for: result)
            await runSecondPassIfWarranted(recognitionImage: recognitionImage, contextImage: contextImage, firstPass: result)
        } catch {
            // Recognition is best-effort — the user can always fill the form
            // in manually, so a failure here shouldn't block the flow. With
            // no AI result, the spot is treated as manual (no points).
            debugLog("recognition FAILED: \(error.localizedDescription)")
            aiResult = nil
            matchedDefinition = nil
        }

        // Checked once matchedDefinition is final (after any second pass
        // above) — best-effort, never blocks the confirmation screen.
        if let matchedDefinition {
            claimStatus = await gameProgressService.claimStatus(forCarDefinitionID: matchedDefinition.definition.id)
            isFirstTimeSpot = (try? await scoringService.isFirstTimeSpot(carDefinitionID: matchedDefinition.definition.id)) ?? false
        } else {
            claimStatus = .notClaimed
            isFirstTimeSpot = false
        }

        // Location isn't needed until submit — resolve it in the background
        // so a slow GPS fix never blocks the confirmation screen. Skipped
        // when reviewing a previously queued offline draft
        // (`reviewOfflineDraft`): `latitude`/`longitude`/`locationLabel`
        // are already seeded from where the car actually *was* when it was
        // spotted — resolving "now" here would silently relocate the spot
        // to wherever the user happens to be standing at review time.
        if resolveLocation {
            Task { [weak self] in
                guard let self else { return }
                let vague = await locationService.currentVagueLocation()
                self.locationLabel = vague.label
                self.latitude = vague.latitude
                self.longitude = vague.longitude
            }
        }

        stage = .confirming
    }

    /// Called when the network is unreachable at the moment the photo would
    /// otherwise be uploaded (see `uploadAndRecognize`). Resolves whatever
    /// device metadata is available on-device — GPS is local-only, so it
    /// still resolves with no network; only the reverse-geocode label
    /// degrades to "Unknown area" (see `LocationService.currentVagueLocation`)
    /// — then hands the full-resolution image to `SpotUploadQueue` for
    /// background upload once connectivity returns.
    private func saveOfflineDraft(fullImage: UIImage) async {
        stage = .processing("Saving offline…")

        let vague = await locationService.currentVagueLocation()
        latitude = vague.latitude
        longitude = vague.longitude
        locationLabel = vague.label

        guard let userID = try? await supabase.auth.session.user.id else {
            errorMessage = "Couldn't save this spot — try again."
            stage = .idle
            return
        }

        offlineDraft = spotUploadQueue.enqueue(
            image: fullImage,
            latitude: latitude,
            longitude: longitude,
            locationLabel: locationLabel,
            userID: userID,
            make: nil,
            model: nil
        )
        stage = .offlineSaved
    }

    /// Called by the offline confirmation screen if the user optionally
    /// types in a make/model guess after the draft's already queued — an
    /// empty field is saved as `nil` (unverified draft, no guess), matching
    /// `saveOfflineDraft`'s initial `nil, nil`.
    func updateOfflineDraft(make: String, model: String) {
        guard let offlineDraft else { return }
        let trimmedMake = make.trimmingCharacters(in: .whitespaces)
        let trimmedModel = model.trimmingCharacters(in: .whitespaces)
        spotUploadQueue.updateDraft(
            id: offlineDraft.id,
            make: trimmedMake.isEmpty ? nil : trimmedMake,
            model: trimmedModel.isEmpty ? nil : trimmedModel
        )
    }

    /// Called when the user taps the "You have offline spots ready" banner
    /// (see `CameraSpottingView`) — pulls one queued draft's saved photo +
    /// metadata back into this view model and re-runs the normal live
    /// upload/recognize pipeline on it, exactly as if it had just been
    /// captured fresh, landing on the standard `.confirming` review screen
    /// before it's actually posted (via the ordinary `submit()` path, with
    /// full recognition and points-eligibility — this is the *only* way a
    /// queued draft ever gets posted; see `SpotUploadQueue`'s doc comment).
    /// Only valid from `.idle` — a banner tap can't land mid-capture. The
    /// draft's queued copy is removed as soon as it's
    /// handed off (`SpotUploadQueue.dequeueForReview`), since this review is
    /// now the flow that uploads/posts it.
    func reviewOfflineDraft(_ draft: DraftSpot) {
        guard stage == .idle, let image = spotUploadQueue.dequeueForReview(draft) else { return }
        loadDraftIntoReview(draft, image: image)
    }

    /// `image` is the already-resolved photo (dequeued by the caller);
    /// this only ever seeds view-model state, never touches the queue.
    private func loadDraftIntoReview(_ draft: DraftSpot, image: UIImage) {
        isReviewingQueuedDraft = true
        processedImage = image
        latitude = draft.latitude
        longitude = draft.longitude
        locationLabel = draft.locationLabel
        // Seeded from the draft purely so the confirmation screen isn't
        // blank while recognition runs — a visual placeholder only. Once
        // `uploadAndRecognize` below reaches `applyRecognition`, the AI's
        // result unconditionally overwrites both fields (including back to
        // blank, if the AI has no guess) — structural AI data takes
        // absolute precedence over whatever was manually typed offline, by
        // design, so the posted spot is never a stale/inconsistent mix of
        // "sometimes the manual guess, sometimes the AI's."
        make = draft.make ?? ""
        model = draft.model ?? ""
        isLikelyScreenPhoto = false
        Task { await uploadAndRecognize(fullImage: image, recognitionImage: image, resolveLocation: false) }
    }

    /// Bound to the confirmation screen's top-left "Retake" button — see
    /// `CarConfirmationView`'s `header`. During a queued-draft review,
    /// "Retake" means "discard this one," not "fix this photo": the draft
    /// was already removed from `SpotUploadQueue`/disk the moment it was
    /// pulled in for review (see `SpotUploadQueue.dequeueForReview`), so
    /// there's nothing left to explicitly delete here — `retake()`'s
    /// existing reset already drops the only remaining copy (the in-memory
    /// `processedImage`) and returns to the live lens. No chaining to a next
    /// draft — one review at a time; the user reopens Notification Center
    /// themselves when they're ready for another. Kept as its own named
    /// entry point (distinct from a bare `retake()` call elsewhere) purely
    /// so the confirmation screen's intent — "discard" vs. a mid-flow
    /// "retake this photo" — stays legible at the call site.
    func discardCurrentReviewOrRetake() {
        retake()
    }

    /// A cheap first pass (low detail) is enough for most spots. Only
    /// escalates to a second, higher-detail pass when it's actually likely
    /// to change the outcome: the tentative match is a
    /// high-rarity car (worth double-checking before trusting), or the
    /// first pass wasn't confident but the photo itself looks usable
    /// (worth a better look, rather than a bad photo we can't improve on).
    /// Never blocks the flow on failure — the first-pass result stands.
    private func runSecondPassIfWarranted(
        recognitionImage: UIImage, contextImage: UIImage?, firstPass: CarRecognitionResult
    ) async {
        guard RecognitionConfig.enableSecondPassVerification else { return }

        let isHighRarityMatch = matchedDefinition?.definition.rarityTier.isHighRarity ?? false
        let isLowConfidenceButUsablePhoto = firstPass.confidence < RecognitionConfig.firstPassConfidenceThreshold
            && (localQualityScore ?? 0) >= RecognitionConfig.minimumImageQualityForSecondPass

        guard isHighRarityMatch || isLowConfidenceButUsablePhoto else {
            debugLog("second pass skipped: isHighRarityMatch=\(isHighRarityMatch) isLowConfidenceButUsablePhoto=\(isLowConfidenceButUsablePhoto)")
            return
        }
        debugLog("second pass triggered: isHighRarityMatch=\(isHighRarityMatch) isLowConfidenceButUsablePhoto=\(isLowConfidenceButUsablePhoto)")

        guard let secondPass = try? await recognitionService.recognize(
            image: recognitionImage, contextImage: contextImage, detail: .high
        ) else { return }

        // A second pass isn't assumed better just because it cost more —
        // only adopt it if it actually improved on (or matches) the first.
        guard secondPass.confidence >= RecognitionConfig.secondPassConfidenceThreshold
            || secondPass.confidence >= firstPass.confidence else {
            debugLog("second pass result discarded (confidence=\(secondPass.confidence) didn't clear bar or beat first pass=\(firstPass.confidence))")
            return
        }

        applyRecognition(secondPass)
        matchedDefinition = try? await carDefinitionService.findBestCarDefinitionMatch(for: secondPass)
        logVerificationReasoning(for: secondPass)
    }

    /// Prefills the form from the AI guess. Make/model/color always
    /// prefill. Year prefills to the median of the AI's estimated range
    /// (rounded up), still freely editable via the year picker — the AI
    /// never returns a single year, only a broad range. Trim is always
    /// left to the user — the AI no longer identifies it (see
    /// `CarRecognitionResult`).
    private func applyRecognition(_ result: CarRecognitionResult) {
        aiResult = result
        // The server sanitizes a missing guess to the literal string
        // "Unknown" (see recognize-car/index.ts's sanitizeIdentification) —
        // treat that as no guess at all rather than prefilling the word
        // "Unknown" into the field.
        make = Self.isRealGuess(result.make) ? result.make : ""
        model = Self.isRealGuess(result.model) ? result.model : ""
        color = Self.isRealGuess(result.color) ? result.color : ""
        // The AI only ever returns a broad estimated range, never a single
        // year — prefill with the range's median (rounded up on a tie) as
        // a concrete, still-editable starting guess rather than leaving
        // the field blank.
        if let start = result.estimatedYearStart, let end = result.estimatedYearEnd {
            year = "\((start + end + 1) / 2)"
        } else {
            year = ""
        }
    }

    /// Whether an AI-returned make/color string is an actual guess, as
    /// opposed to the server's "Unknown" placeholder for "no guess".
    private static func isRealGuess(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        return !trimmed.isEmpty && trimmed.caseInsensitiveCompare("unknown") != .orderedSame
    }

    private func debugLog(_ message: String) {
        #if DEBUG
        print("[CameraSpottingViewModel] \(message)")
        #endif
    }

    /// Debug-only: explains why a spot did/didn't verify, so a "recognition
    /// isn't working" report can be diagnosed as OpenAI's guess itself,
    /// Swift-side confidence gating against the matched rarity tier, or a
    /// retake-blocking conflict — rather than guessed at blind.
    private func logVerificationReasoning(for result: CarRecognitionResult) {
        #if DEBUG
        let tier = matchedDefinition?.definition.rarityTier ?? .common
        debugLog(
            "verification: aiStatus=\(result.verificationStatus.rawValue) confidence=\(result.confidence)" +
            " matchedTier=\(tier.rawValue) requiredConfidence=\(tier.requiredConfidence)" +
            " effectiveStatus=\(effectiveVerificationStatus.rawValue) earnsPoints=\(earnsPoints)"
        )
        if let reason = mismatchReason {
            debugLog("retake required: \(reason)")
        }
        #endif
    }

    /// Back to the capture state — used by both the explicit "Retake"
    /// button and "Spot another" after a successful post.
    func retake() {
        processedImage = nil
        aiResult = nil
        matchedDefinition = nil
        localQualityScore = nil
        isLikelyScreenPhoto = false
        claimStatus = .notClaimed
        isFirstTimeSpot = false
        uploadedImageURL = nil
        offlineDraft = nil
        isReviewingQueuedDraft = false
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
        let aiResult = self.aiResult
        let localQualityScore = self.localQualityScore
        let finalMake = make.trimmingCharacters(in: .whitespaces)
        let finalModel = model.trimmingCharacters(in: .whitespaces)
        let finalYear = Int(year.trimmingCharacters(in: .whitespaces))

        Task {
            do {
                stage = .processing("Posting spot…")

                // Re-match against the *final* user-confirmed make/model.
                // `trim` here is always nil — the AI no longer identifies
                // trim at all (see `CarRecognitionResult`), so a
                // user-typed trim (e.g. "M3" on a photo the AI only
                // confirmed as a "3 Series") can never move the catalog
                // match to a higher-rarity entry. That's a deliberate
                // consequence of dropping AI trim, not a bug: trim-based
                // rarity escalation is off until trim identification comes
                // back, rather than trusting an unverified user claim.
                //
                // TODO: revisit once past MVP testing — either bring AI
                // trim identification back (see recognize-car/index.ts's
                // history) or decide trim should stay purely cosmetic
                // for good. For now, intentionally zero influence on points.
                // Catalog re-match uses the AI's own make/model, not the
                // user's typed text, whenever the edit is still
                // "compatible" (see `CarRecognitionService.isCompatibleEdit`)
                // — e.g. "RAV4" edited to "RAV4 Hybrid" or "RAV4 H" is
                // still a RAV4 for matching/points purposes, it just
                // wouldn't happen to find a catalog entry for the exact
                // edited string otherwise. An incompatible edit (a real
                // rename) either already got hard-blocked upstream by
                // `requiresRetake` at high AI confidence, or — at lower
                // confidence, where `conflicts` never blocks — falls back
                // to matching the user's own typed text, same as any
                // other free-typed car.
                let matchMake: String
                let matchModel: String
                if let aiResult, CarRecognitionService.isCompatibleEdit(
                    userMake: finalMake, userModel: finalModel, aiResult: aiResult
                ) {
                    matchMake = aiResult.make
                    matchModel = aiResult.model
                } else {
                    matchMake = finalMake
                    matchModel = finalModel
                }

                let finalMatch = try? await carDefinitionService.findBestCarDefinitionMatch(
                    make: matchMake,
                    model: matchModel,
                    trim: nil,
                    estimatedYearStart: finalYear ?? aiResult?.estimatedYearStart,
                    estimatedYearEnd: finalYear ?? aiResult?.estimatedYearEnd,
                    bodyStyle: aiResult?.bodyStyle
                )

                let breakdown = await pointBreakdown(
                    countsForPoints: countsForPoints,
                    match: finalMatch,
                    aiResult: aiResult,
                    localQualityScore: localQualityScore
                )

                let trimmedCaption = caption.trimmingCharacters(in: .whitespacesAndNewlines)
                let trimmedLocation = locationLabel.trimmingCharacters(in: .whitespaces)
                let trimmedColor = color.trimmingCharacters(in: .whitespaces)
                let trimmedTrim = trim.trimmingCharacters(in: .whitespaces)
                let spot = try await spotService.createSpot(
                    make: finalMake,
                    model: finalModel,
                    year: finalYear,
                    color: trimmedColor.isEmpty ? nil : trimmedColor,
                    trim: trimmedTrim.isEmpty ? nil : trimmedTrim,
                    imageURL: imageURL,
                    latitude: latitude,
                    longitude: longitude,
                    locationLabel: trimmedLocation.isEmpty ? "Unknown area" : trimmedLocation,
                    note: trimmedCaption.isEmpty ? nil : trimmedCaption,
                    verificationStatus: verificationStatus.rawValue,
                    aiConfidence: aiResult?.confidence,
                    countsForPoints: countsForPoints,
                    challengeID: activeChallengeID,
                    carDefinitionID: finalMatch?.definition.id,
                    aiMake: aiResult?.make,
                    aiModel: aiResult?.model,
                    aiEstimatedYearStart: aiResult?.estimatedYearStart,
                    aiEstimatedYearEnd: aiResult?.estimatedYearEnd,
                    aiBodyStyle: aiResult?.bodyStyle,
                    // Column is named for its AI-sourced past, but now
                    // holds PhotoQualityAnalyzer's on-device score instead
                    // — see `CarRecognitionResult`'s doc comment.
                    aiImageQualityScore: localQualityScore,
                    basePointsAwarded: breakdown.basePoints,
                    bonusPointsAwarded: breakdown.bonusPoints,
                    awardedPoints: breakdown.totalPoints
                )

                // Best-effort side effects — a spot the user can already see
                // in their Garage shouldn't be reported as "failed" just
                // because the feed/notification write hiccuped.
                try? await activityService.logCarSpotted(carSpotID: spot.id)
                try? await notificationService.notifyFriendsOfSpot(carSpotID: spot.id, carName: "\(spot.make) \(spot.model)")
                // Records this spot against any active Spot Race games the
                // user is a joined participant in — no-ops entirely for an
                // unverified/no-points spot (checked first thing inside).
                try? await gameProgressService.recordSpotAgainstActiveGames(spot: spot)

                stage = .success

                // One review at a time, not a carousel: a queued draft's
                // successful post returns straight to the live lens instead
                // of resting on this screen waiting for a "Spot another"
                // tap — the queue's own count (and the Notifications badge
                // it feeds, via `pendingDrafts` having already been
                // decremented back when this draft was dequeued for review)
                // updates on its own; there's nothing more to chain into.
                // An ordinary fresh capture is unaffected — always rests on
                // the success screen, exactly as before.
                if isReviewingQueuedDraft {
                    isReviewingQueuedDraft = false
                    // Brief pause so "Spot posted" is actually visible for a
                    // beat before it's replaced by the live camera lens.
                    try? await Task.sleep(nanoseconds: 900_000_000)
                    retake()
                }
            } catch is CancellationError {
                stage = .confirming
            } catch {
                errorMessage = error.localizedDescription
                stage = .confirming
            }
        }
    }

    /// Computes the point breakdown for submission. Deliberately zeroes
    /// everything out when the spot doesn't count for points — "do not
    /// over-award uncertain recognition" is enforced at the data layer,
    /// not just via the separate `countsForPoints` flag, so nothing
    /// downstream can accidentally sum an unverified spot's points. A
    /// verified spot that didn't match any catalog entry still earns a
    /// flat 1 point rather than 0 — it's a confirmed real car, just not
    /// one we have rarity data for yet.
    private func pointBreakdown(
        countsForPoints: Bool,
        match: CarDefinitionService.Match?,
        aiResult: CarRecognitionResult?,
        localQualityScore: Double?
    ) async -> SpotPointBreakdown {
        guard countsForPoints else {
            return SpotPointBreakdown(basePoints: 0, bonusPoints: 0, totalPoints: 0)
        }
        guard let match else {
            return SpotPointBreakdown(basePoints: 1, bonusPoints: 0, totalPoints: 1)
        }

        let isFirstTime = (try? await scoringService.isFirstTimeSpot(carDefinitionID: match.definition.id)) ?? false

        // Only a specific, non-generic, non-fallback match at genuinely
        // high AI confidence counts as "exact model" for the bonus — a
        // generic body-style match or a make-model-only match (year
        // range didn't line up) isn't a confirmed exact model.
        let isHighConfidenceExactModel = aiResult?.verificationStatus == .verified
            && (aiResult?.confidence ?? 0) >= CarRecognitionResult.highConfidenceThreshold
            && (match.quality == .exactWithTrim || match.quality == .makeModelYear)

        return SpotScoringService.calculateSpotPoints(
            basePoints: match.definition.basePoints,
            isFirstTime: isFirstTime,
            isHighConfidenceExactModel: isHighConfidenceExactModel,
            imageQualityScore: localQualityScore
        )
    }
}

private extension URLError {
    /// True for the specific `URLError` codes that mean "the network
    /// itself isn't there," as opposed to a real request/server failure —
    /// used to route an upload failure into `saveOfflineDraft` only when
    /// it's actually a connectivity problem.
    var isConnectivityFailure: Bool {
        switch code {
        case .notConnectedToInternet, .networkConnectionLost, .timedOut,
             .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed, .dataNotAllowed:
            return true
        default:
            return false
        }
    }
}
