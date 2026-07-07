import SwiftUI

struct CameraSpottingView: View {
    @StateObject private var viewModel = CameraSpottingViewModel()
    // Owned here, not by CustomCameraView — this view stays mounted for
    // the whole camera flow, so the same AVCaptureSession persists across
    // retakes instead of being torn down and rebuilt every time. See
    // CustomCameraView's doc comment on its sessionManager property.
    @StateObject private var sessionManager = CameraSessionManager()

    var body: some View {
        ZStack {
            AppColor.background.ignoresSafeArea()

            switch viewModel.stage {
            case .idle:
                CustomCameraView(onCapture: viewModel.didCapture, sessionManager: sessionManager)
            case .processing(let message):
                ProcessingOverlay(message: message)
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
