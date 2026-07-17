import SwiftUI

struct CameraSpottingView: View {
    @StateObject private var viewModel = CameraSpottingViewModel()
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
