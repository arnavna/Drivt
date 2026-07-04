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

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if sessionManager.permissionState == .authorized {
                CameraPreviewView(session: sessionManager.session)
                    .ignoresSafeArea()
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
                bottomBar
            }

            if sessionManager.permissionState == .denied {
                permissionDeniedOverlay
            }
        }
        .onAppear { sessionManager.requestAccessAndStart() }
        .onDisappear { sessionManager.stopSession() }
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

#Preview {
    CustomCameraView(onCapture: { _ in }, sessionManager: CameraSessionManager())
}
