import SwiftUI

struct CameraSpottingView: View {
    @StateObject private var viewModel = CameraSpottingViewModel()
    @EnvironmentObject private var router: AppRouter
    // External singleton, not owned here — see `SpotUploadQueue.swift`.
    // `@ObservedObject` (not `@StateObject`) since this view doesn't create
    // or own its lifecycle. Only needed here to resolve
    // `router.pendingOfflineDraftReviewID` back into an actual `DraftSpot` —
    // the offline-sync entry point itself now lives in Notification Center,
    // not this view (see `NotificationCenterView`'s `OfflineSyncSection`).
    @ObservedObject private var spotUploadQueue = SpotUploadQueue.shared
    // Owned here, not by CustomCameraView — this view stays mounted for
    // the whole camera flow, so the same AVCaptureSession persists across
    // retakes instead of being torn down and rebuilt every time. See
    // CustomCameraView's doc comment on its sessionManager property.
    @StateObject private var sessionManager = CameraSessionManager()
    // Also owned here rather than by CustomCameraView specifically: this
    // view's onAppear/onDisappear covers every stage of the camera flow
    // (idle/processing/cropping/confirming/success), not just the live
    // preview — so speed monitoring stays accurate even if the user backs
    // out to crop/confirm and then Retakes back into the live preview,
    // instead of starting blind each time.
    @StateObject private var speedLock = SpeedLockService()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            AppColor.background.ignoresSafeArea()

            switch viewModel.stage {
            case .idle:
                CustomCameraView(onCapture: viewModel.didCapture, sessionManager: sessionManager, speedLock: speedLock)
            case .processing(let message):
                // `processedImage` is nil only during the very first
                // "Blurring plate…" step (set right after it finishes) —
                // every later processing stage (upload/recognize/post) has
                // it available, so the overlay shows the actual photo
                // dimmed behind the spinner rather than a flat background
                // for most of the flow.
                ProcessingOverlay(message: message, backgroundImage: viewModel.processedImage)
            case .cropping:
                if let image = viewModel.processedImage {
                    CarCropView(image: image, onConfirm: viewModel.confirmCrop, onRetake: viewModel.retake)
                }
            case .confirming:
                if let image = viewModel.processedImage {
                    CarConfirmationView(viewModel: viewModel, image: image)
                }
            case .offlineSaved:
                OfflineSpotSavedView(viewModel: viewModel)
            case .success:
                successState
            }
        }
        .alert(
            "Couldn't post that spot",
            isPresented: Binding(
                get: { viewModel.errorMessage != nil },
                set: { if !$0 { viewModel.errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
        .task { await viewModel.fetchActiveChallenge() }
        .task { await viewModel.loadMakeOptions() }
        .task { await viewModel.loadMakeModelPairs() }
        .task { await viewModel.loadCurrentStreak() }
        .task { await viewModel.checkActiveGameMembership() }
        // This view is always the root of the Camera tab's own NavigationStack
        // (see RootTabView) and never pushes anything onto it, so the system
        // nav bar here is permanently empty — no title, no back button — yet
        // still reserves space at the very top of the screen. Every stage
        // already has its own custom header (CarConfirmationView's "Retake"
        // row, CarCropView's header), so that reserved bar is pure dead
        // space — except it isn't harmless: content that scrolls under it
        // (CarConfirmationView's ScrollView) can have its top edge's touches
        // swallowed by that empty system bar instead of reaching the custom
        // header button underneath, which is exactly what made "Retake" a
        // no-op right when the AI's guess didn't trigger the separate
        // mismatch alert. Hiding it removes both the dead space and the
        // touch conflict.
        .toolbar(.hidden, for: .navigationBar)
        // Speed monitoring runs for as long as this view (the Camera
        // tab's whole flow) is on screen, and stops the instant it isn't
        // — no location updates while no camera/capture screen is active.
        .onAppear { speedLock.startMonitoring() }
        .onDisappear { speedLock.stopMonitoring() }
        // This app has no background location capability at all (only
        // when-in-use), so a location held from before the app resigns
        // active is definitionally stale the moment it resumes — force a
        // re-lock rather than trust whatever state we happened to end on.
        // Closes the "background the app to bypass an active lock" gap.
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { speedLock.forceRelock() }
        }
        // Deep-linked from Notification Center's offline-sync row (see
        // `NotificationCenterView`'s `OfflineSyncSection` +
        // `AppRouter.showOfflineDraftReview`). Consume-and-clear, mirroring
        // `GamesView`'s handling of `pendingGameID` — `onChange` catches it
        // while this tab is already visible, `onAppear` catches the case
        // where the tab switch itself is what brought this view on screen.
        // Looks the draft back up in `spotUploadQueue.pendingDrafts` by id
        // rather than trusting a copy carried on the router, so a draft
        // that's already been flushed/reviewed by the time this fires is
        // silently a no-op instead of re-posting stale data.
        .onChange(of: router.pendingOfflineDraftReviewID) { _, draftID in
            consumePendingOfflineDraftReview(draftID)
        }
        .onAppear {
            consumePendingOfflineDraftReview(router.pendingOfflineDraftReviewID)
        }
        // Re-tapping the already-selected Camera tab icon — see
        // `RootTabView.selectionBinding` / `AppRouter.cameraTabResetTrigger`.
        // Plain `retake()`, not `discardCurrentReviewOrRetake()`: this is a
        // hard reset back to the live lens, not "discard and continue the
        // carousel" — any remaining queued drafts stay queued, untouched,
        // for next time.
        .onChange(of: router.cameraTabResetTrigger) { _, _ in
            viewModel.retake()
        }
    }

    private func consumePendingOfflineDraftReview(_ draftID: UUID?) {
        guard let draftID else { return }
        router.pendingOfflineDraftReviewID = nil
        guard let draft = spotUploadQueue.pendingDrafts.first(where: { $0.id == draftID }) else { return }
        viewModel.reviewOfflineDraft(draft)
    }

    private var successState: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 44))
                .foregroundColor(AppColor.successGreen)
            Text("Spot posted")
                .font(.title2.bold())
                .foregroundColor(AppColor.textMain)
            Text("Added to your Garage catalog.")
                .font(.subheadline)
                .foregroundColor(AppColor.textMuted)
            Spacer()

            Button(action: viewModel.retake) {
                Text("Spot another")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(AppColor.background)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(AppColor.brakeOrange)
                    .cornerRadius(12)
            }
            .padding(.horizontal, 32)
            .padding(.bottom, 48)
        }
    }
}

/// Shown after `CameraSpottingViewModel.saveOfflineDraft` queues a spot
/// locally because the network was unreachable at upload time. Make/model
/// here are optional and write back into the already-queued
/// `SpotUploadQueue` draft (see `updateOfflineDraft`) — unlike the normal
/// `CarConfirmationView` flow, there's nothing to "submit": the draft
/// uploads itself in the background once connectivity returns.
private struct OfflineSpotSavedView: View {
    @ObservedObject var viewModel: CameraSpottingViewModel
    @ObservedObject private var networkMonitor = NetworkMonitor.shared
    @State private var make = ""
    @State private var model = ""
    @State private var showMakePicker = false
    @State private var showModelPicker = false

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "wifi.slash")
                .font(.system(size: 44))
                .foregroundColor(AppColor.brakeOrange)
            Text("Offline Spot Saved!")
                .font(.title2.bold())
                .foregroundColor(AppColor.textMain)
            Text("No connection right now. Your photo is saved on this device. Head to your notifications to process and recognize the car at any time.")
                .font(.subheadline)
                .foregroundColor(AppColor.textMuted)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)

            VStack(alignment: .leading, spacing: 12) {
                Text("Know the car? (optional)")
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(AppColor.textMuted)

                // Catalog dropdowns (`SpotSearchablePickerSheet`/
                // `SpotModelPickerSheet`, same components `CarConfirmationView`
                // uses) need a trustworthy, current `makeOptions`/
                // `modelOptions` list to search against — only shown once
                // `NetworkMonitor` confirms there's actually a connection
                // again. Offline (including if the link drops again while
                // this screen is still open), this falls back to plain
                // freeform `TextField`s — no live catalog lookup implied.
                if networkMonitor.isConnected {
                    offlinePickerRow(value: make, placeholder: "Select make") {
                        showMakePicker = true
                    }
                    .sheet(isPresented: $showMakePicker) {
                        SpotSearchablePickerSheet(title: "Choose make", options: viewModel.makeOptions, selection: $make)
                    }

                    offlinePickerRow(value: model, placeholder: "Select model") {
                        showModelPicker = true
                    }
                    .sheet(isPresented: $showModelPicker) {
                        SpotModelPickerSheet(options: viewModel.modelOptions(forMake: make), selection: $model)
                    }
                } else {
                    TextField("Make", text: $make)
                        .textFieldStyle(.roundedBorder)
                    TextField("Model", text: $model)
                        .textFieldStyle(.roundedBorder)
                }
            }
            .padding(.horizontal, 32)
            .padding(.top, 8)

            Spacer()

            Button {
                viewModel.updateOfflineDraft(make: make, model: model)
                viewModel.retake()
            } label: {
                Text("Done")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(AppColor.background)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(AppColor.brakeOrange)
                    .cornerRadius(12)
            }
            .padding(.horizontal, 32)
            .padding(.bottom, 48)
        }
    }

    private func offlinePickerRow(
        value: String, placeholder: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack {
                Text(value.isEmpty ? placeholder : value)
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(value.isEmpty ? AppColor.textFaint : AppColor.textMain)
                Spacer()
                Image(systemName: "chevron.down")
                    .font(.caption)
                    .foregroundColor(AppColor.textFaint)
            }
            .padding(12)
            .background(AppColor.raised)
            .cornerRadius(8)
        }
        .buttonStyle(.plain)
    }
}

private struct ProcessingOverlay: View {
    let message: String
    /// The in-progress spot's photo, shown dimmed behind the spinner so
    /// the screen doesn't go flat/dead during blur → upload → recognize →
    /// post — nil only during the very first blur step, before this image
    /// exists yet. See the call site's doc comment.
    let backgroundImage: UIImage?

    var body: some View {
        ZStack {
            if let backgroundImage {
                Image(uiImage: backgroundImage)
                    .resizable()
                    .scaledToFill()
                    .ignoresSafeArea()
                    .clipped()
            }

            // Semi-transparent, not opaque — keeps the photo "subtly
            // visible" per the design direction, while still giving the
            // spinner/message enough contrast to read clearly over any
            // photo content.
            Color.black.opacity(0.55)
                .ignoresSafeArea()

            AppSpinner(size: 56, message: message)
        }
    }
}

#Preview {
    CameraSpottingView()
}
