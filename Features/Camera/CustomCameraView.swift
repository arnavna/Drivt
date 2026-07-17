import SwiftUI

/// Snapchat/Instagram-style in-app camera. This is the Camera tab's root
/// state — the live preview appears immediately, with no "Open camera"
/// button in front of it.
struct CustomCameraView: View {
    var onCapture: (UIImage) -> Void

    // Owned by `CameraSpottingView`, not here — this view fully unmounts
    // and remounts on every retake (capture → crop/confirm → back to
    // idle), so a `@StateObject` here would tear down and rebuild a brand
    // new `AVCaptureSession` each time, racing the old one's async
    // teardown against the new one's startup. Sharing one long-lived
    // manager means retake just pauses/resumes the same session.
    @ObservedObject var sessionManager: CameraSessionManager
    // Owned by CameraSpottingView (covers the whole camera flow, not just
    // this live-preview stage) — see its doc comment. Gates preview,
    // capture, and every camera control here whenever `isLocked`.
    @ObservedObject var speedLock: SpeedLockService
    @State private var isCapturing = false
    /// Starting the session takes a beat even in the healthy case — this
    /// gates the "camera unavailable" fallback so it doesn't flash on
    /// every normal open, only when the session genuinely hasn't come up
    /// after a reasonable grace period.
    @State private var startupGracePeriodPassed = false
    /// `MagnificationGesture`'s value is cumulative scale since the
    /// current gesture began, not a per-frame delta — this is the zoom
    /// factor the gesture started from, so `pinchBaseZoom * gestureValue`
    /// gives the right absolute zoom at every point in the pinch, and
    /// consecutive pinches compose instead of each one resetting to 1x.
    @State private var pinchBaseZoom: CGFloat = 1.0
    /// Where to draw the focus reticle, in this view's own coordinate
    /// space — `nil` when no tap-to-focus is currently showing.
    @State private var focusReticlePosition: CGPoint?
    /// Shown as a small in-viewfinder spinner while the session warms up,
    /// so the brief gap AVFoundation takes on first start (or after a
    /// retake resumes the session) reads as "loading" rather than a
    /// freeze — without covering the whole screen and making the app look
    /// unresponsive. Starts opaque and fades out once frames are actually
    /// flowing (`isSessionRunning`), not merely once permission is granted.
    @State private var warmupSpinnerOpacity: Double = 1

    private var showRetryFallback: Bool {
        sessionManager.permissionState == .authorized
            && !sessionManager.isSessionRunning
            && startupGracePeriodPassed
    }

    /// Live preview/zoom only ever render when both the camera itself is
    /// authorized *and* the speed lock isn't engaged — either one alone
    /// isn't enough.
    private var canShowLivePreview: Bool {
        sessionManager.permissionState == .authorized && !speedLock.isLocked
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if canShowLivePreview {
                CameraPreviewView(session: sessionManager.session) { viewPoint, devicePoint in
                    sessionManager.focus(at: devicePoint)
                    showFocusReticle(at: viewPoint)
                }
                .ignoresSafeArea()
                .gesture(
                    MagnificationGesture()
                        .onChanged { value in
                            sessionManager.setZoomFactor(pinchBaseZoom * value)
                        }
                        .onEnded { _ in
                            pinchBaseZoom = sessionManager.zoomFactor
                        }
                )
            }

            if let focusReticlePosition {
                FocusReticle()
                    .position(focusReticlePosition)
                    .allowsHitTesting(false)
            }

            // Night Drive tint over the live feed so the top/bottom controls stay legible.
            LinearGradient(
                colors: [AppColor.background.opacity(0.55), .clear, AppColor.background.opacity(0.65)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)

            VStack {
                topBar
                Spacer()
                if canShowLivePreview {
                    zoomIndicator
                }
                bottomBar
            }

            // Priority order: the speed lock always wins over every other
            // overlay — while moving, nothing else about the camera's
            // state (permission, a stalled session) matters until it's
            // safe again.
            if speedLock.isLocked {
                speedLockOverlay
            } else if sessionManager.permissionState == .denied {
                permissionDeniedOverlay
            } else if showRetryFallback {
                cameraUnavailableOverlay
            }
        }
        .onAppear {
            // `speedLock.isLocked` already reflects its resting/fail-safe
            // state from the moment the service is constructed, well
            // before monitoring even starts — so skipping the session
            // start here whenever already locked means the hardware
            // itself never spins up behind the lock overlay in that
            // case, not just that its preview is hidden. The `onChange`
            // below starts it once actually safe.
            guard !speedLock.isLocked else { return }
            startupGracePeriodPassed = false
            warmupSpinnerOpacity = 1
            sessionManager.requestAccessAndStart()
            Task {
                try? await Task.sleep(for: .seconds(2))
                startupGracePeriodPassed = true
            }
        }
        .onDisappear { sessionManager.stopSession() }
        // The session manager resets its own zoomFactor to 1.0 on a
        // camera flip (a zoom level from the back camera's telephoto
        // range means nothing on the front camera) — keep the pinch
        // gesture's base in sync so the next pinch starts from there too.
        .onChange(of: sessionManager.isFrontCamera) { _, _ in
            pinchBaseZoom = 1.0
        }
        // Fades the warmup spinner away only once frames are actually
        // flowing — tracks `isSessionRunning` rather than
        // `permissionState` so the reveal lines up with real video, not
        // just the moment `startRunning()` was requested.
        .onChange(of: sessionManager.isSessionRunning) { _, isRunning in
            guard isRunning else { return }
            withAnimation(.easeOut(duration: 0.35)) {
                warmupSpinnerOpacity = 0
            }
        }
        // Actually stops the hardware session while locked — not just
        // hiding the preview UI — and resumes it once safely unlocked
        // again. Resets the startup grace period the same way `onAppear`/
        // `Retry` already do, so a resume doesn't immediately flash the
        // "camera unavailable" fallback before the session has had a
        // moment to come back up.
        .onChange(of: speedLock.isLocked) { _, locked in
            if locked {
                sessionManager.stopSession()
            } else if sessionManager.permissionState == .authorized {
                startupGracePeriodPassed = false
                sessionManager.requestAccessAndStart()
                Task {
                    try? await Task.sleep(for: .seconds(2))
                    startupGracePeriodPassed = true
                }
            }
        }
    }

    /// Live "1.2x" readout — only really informative once zoomed at all,
    /// but showing it always (rather than just while pinching) matches
    /// how the system Camera app behaves and avoids the indicator
    /// popping in/out as a separate distraction during the pinch itself.
    private var zoomIndicator: some View {
        Text(String(format: "%.1f×", sessionManager.zoomFactor))
            .font(.caption.weight(.semibold))
            .foregroundColor(AppColor.textMain)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color.black.opacity(0.35))
            .clipShape(Capsule())
            .padding(.bottom, 10)
    }

    private var topBar: some View {
        HStack {
            Text("Spot a car")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(AppColor.textMain)

            Spacer()

            iconButton(
                system: sessionManager.isFlashOn ? "bolt.fill" : "bolt.slash.fill",
                tint: sessionManager.isFlashOn ? AppColor.amber : AppColor.textMain,
                action: sessionManager.toggleFlash
            )
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private var bottomBar: some View {
        ZStack {
            captureButton

            HStack {
                AppSpinner(size: 24)
                    .opacity(warmupSpinnerOpacity)
                    .allowsHitTesting(false)
                    .padding(.leading, 28)

                Spacer()

                iconButton(
                    system: "arrow.triangle.2.circlepath.camera.fill",
                    tint: AppColor.textMain,
                    action: sessionManager.flipCamera
                )
                .padding(.trailing, 28)
            }
        }
        .padding(.bottom, 28)
    }

    private var captureButton: some View {
        Button(action: capture) {
            ZStack {
                Circle()
                    .stroke(AppColor.textMain, lineWidth: 4)
                    .frame(width: 76, height: 76)
                Circle()
                    .fill(AppColor.brakeOrange)
                    .frame(width: 62, height: 62)
            }
        }
        .disabled(sessionManager.permissionState != .authorized || speedLock.isLocked || isCapturing)
        .opacity(isCapturing ? 0.5 : 1)
    }

    private func iconButton(system: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: system)
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(tint)
                .frame(width: 40, height: 40)
                .background(Color.black.opacity(0.35))
                .clipShape(Circle())
        }
        .disabled(sessionManager.permissionState != .authorized || speedLock.isLocked)
    }

    /// Shown whenever `speedLock.isLocked` — always takes priority over
    /// the camera's own permission/unavailable overlays (see the `body`
    /// ordering above). The primary message is always the exact required
    /// copy; the "Open Settings" affordance only appears in the specific
    /// case where the *real* reason is denied location permission (with
    /// no data, the lock can never verify it's safe), so that state isn't
    /// a permanent dead end.
    private var speedLockOverlay: some View {
        VStack(spacing: 16) {
            Image(systemName: "lock.fill")
                .font(.system(size: 36))
                .foregroundColor(AppColor.textFaint)
            Text("Camera Locked")
                .font(.title3.bold())
                .foregroundColor(AppColor.textMain)
            Text(SpeedLockService.lockMessage)
                .font(.subheadline)
                .foregroundColor(AppColor.textMuted)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)

            if speedLock.isLocationPermissionDenied {
                Text("Location access is off, so we can't verify it's safe to use the camera.")
                    .font(.caption)
                    .foregroundColor(AppColor.textFaint)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)

                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundColor(AppColor.background)
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .background(AppColor.brakeOrange)
                .cornerRadius(12)
            }
        }
        .padding(24)
        .background(AppColor.surface)
        .cornerRadius(16)
        .padding(.horizontal, 32)
    }

    private var permissionDeniedOverlay: some View {
        VStack(spacing: 16) {
            Image(systemName: "camera.fill")
                .font(.system(size: 36))
                .foregroundColor(AppColor.textFaint)
            Text("Camera access is off")
                .font(.title3.bold())
                .foregroundColor(AppColor.textMain)
            Text("Turn on camera access in Settings to spot a car.")
                .font(.subheadline)
                .foregroundColor(AppColor.textMuted)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)

            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundColor(AppColor.background)
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .background(AppColor.brakeOrange)
            .cornerRadius(12)
        }
        .padding(24)
        .background(AppColor.surface)
        .cornerRadius(16)
        .padding(.horizontal, 32)
    }

    /// Shown when permission is granted but the session still isn't
    /// delivering frames after a grace period — e.g. a runtime error or
    /// interruption `CameraSessionManager` couldn't self-heal from. Gives
    /// the user a real recovery action instead of a silent black screen
    /// that used to require force-quitting the app to escape.
    private var cameraUnavailableOverlay: some View {
        VStack(spacing: 16) {
            Image(systemName: "camera.metering.unknown")
                .font(.system(size: 36))
                .foregroundColor(AppColor.textFaint)
            Text("Camera unavailable")
                .font(.title3.bold())
                .foregroundColor(AppColor.textMain)
            Text("Something interrupted the camera. Try again.")
                .font(.subheadline)
                .foregroundColor(AppColor.textMuted)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)

            Button("Retry") {
                startupGracePeriodPassed = false
                sessionManager.retry()
                Task {
                    try? await Task.sleep(for: .seconds(2))
                    startupGracePeriodPassed = true
                }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundColor(AppColor.background)
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .background(AppColor.brakeOrange)
            .cornerRadius(12)
        }
        .padding(24)
        .background(AppColor.surface)
        .cornerRadius(16)
        .padding(.horizontal, 32)
    }

    /// Shows the focus reticle at `point`, then clears it after a beat —
    /// guarded so a slower-firing clear from an *earlier* tap can't wipe
    /// out a newer tap's still-showing reticle.
    private func showFocusReticle(at point: CGPoint) {
        withAnimation(.easeOut(duration: 0.15)) {
            focusReticlePosition = point
        }
        Task {
            try? await Task.sleep(for: .seconds(0.8))
            if focusReticlePosition == point {
                withAnimation(.easeIn(duration: 0.2)) {
                    focusReticlePosition = nil
                }
            }
        }
    }

    private func capture() {
        // Defense in depth alongside the button's own `.disabled` above —
        // never actually capture while the speed lock is engaged, even if
        // the UI's enabled-state were ever somehow out of sync.
        guard !isCapturing, !speedLock.isLocked else { return }
        isCapturing = true
        sessionManager.capturePhoto { image in
            isCapturing = false
            if let image {
                onCapture(image)
            }
        }
    }
}

/// Yellow square that briefly appears where the user tapped to focus —
/// same visual language as the system Camera app.
private struct FocusReticle: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 4)
            .stroke(AppColor.amber, lineWidth: 1.5)
            .frame(width: 72, height: 72)
    }
}

#Preview {
    CustomCameraView(onCapture: { _ in }, sessionManager: CameraSessionManager(), speedLock: SpeedLockService())
}
