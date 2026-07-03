import SwiftUI
import UIKit
import AVFoundation

struct CameraSpottingView: View {
    @StateObject private var viewModel = CameraSpottingViewModel()
    @State private var showCameraPicker = false
    @State private var showPermissionAlert = false

    var body: some View {
        ZStack {
            AppColor.background.ignoresSafeArea()

            switch viewModel.stage {
            case .idle:
                idleState
            case .processing(let message):
                ProcessingOverlay(message: message)
            case .confirming:
                if let image = viewModel.processedImage {
                    CarConfirmationView(viewModel: viewModel, image: image)
                }
            case .success:
                successState
            }
        }
        .fullScreenCover(isPresented: $showCameraPicker) {
            CameraPicker(
                onCapture: { image in
                    showCameraPicker = false
                    viewModel.didCapture(image)
                },
                onCancel: { showCameraPicker = false }
            )
            .ignoresSafeArea()
        }
        .alert("Camera access is off", isPresented: $showPermissionAlert) {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Turn on camera access in Settings to spot a car.")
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
    }

    private var idleState: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "camera.viewfinder")
                .font(.system(size: 44))
                .foregroundColor(AppColor.textFaint)
            Text("Spot a car")
                .font(.title2.bold())
                .foregroundColor(AppColor.textMain)
            Text("Snap a car in the wild — we'll guess what it is, you confirm.")
                .font(.subheadline)
                .foregroundColor(AppColor.textMuted)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
            Spacer()

            Button(action: requestCamera) {
                HStack(spacing: 8) {
                    Image(systemName: "camera.fill")
                    Text("Open camera")
                }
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

    private func requestCamera() {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            viewModel.errorMessage = "Camera isn't available on this device."
            return
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            showCameraPicker = true
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    if granted {
                        showCameraPicker = true
                    } else {
                        showPermissionAlert = true
                    }
                }
            }
        default:
            showPermissionAlert = true
        }
    }
}

private struct ProcessingOverlay: View {
    let message: String

    var body: some View {
        VStack(spacing: 14) {
            ProgressView()
                .tint(AppColor.brakeOrange)
                .scaleEffect(1.2)
            Text(message)
                .font(.subheadline.weight(.medium))
                .foregroundColor(AppColor.textMuted)
        }
    }
}

#Preview {
    CameraSpottingView()
}
