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

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if sessionManager.permissionState == .authorized {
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
                if sessionManager.permissionState == .authorized {
                    zoomIndicator
                }
                bottomBar
            }

            if sessionManager.permissionState == .denied {
                permissionDeniedOverlay
            }

            if showRetryFallback {
                cameraUnavailableOverlay
            }
        }
        .onAppear {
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
        .disabled(sessionManager.permissionState != .authorized || isCapturing)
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
        .disabled(sessionManager.permissionState != .authorized)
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
        guard !isCapturing else { return }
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
    CustomCameraView(onCapture: { _ in }, sessionManager: CameraSessionManager())
}
