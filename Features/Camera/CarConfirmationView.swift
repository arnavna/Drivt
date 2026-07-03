import SwiftUI

/// The confirm/edit step of the spotting flow — photo up top, the AI's
/// guess, then editable fields and the submit button. This is the
/// "social post composer meets game submission screen" surface from the
/// product brief: one photo-led screen, not a generic form.
struct CarConfirmationView: View {
    @ObservedObject var viewModel: CameraSpottingViewModel
    let image: UIImage

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header

                SpotPhotoPreview(image: image)
                    .padding(.horizontal, 16)

                if let aiResult = viewModel.aiResult {
                    AIRecognitionCard(result: aiResult)
                        .padding(.horizontal, 16)
                }

                SpotComposerFields(
                    year: $viewModel.year,
                    make: $viewModel.make,
                    model: $viewModel.model,
                    color: $viewModel.color,
                    trim: $viewModel.trim,
                    caption: $viewModel.caption,
                    locationLabel: $viewModel.locationLabel
                )
                .padding(.horizontal, 16)

                if let blockMessage = viewModel.blockMessage {
                    Text(blockMessage)
                        .font(.caption)
                        .foregroundColor(.red)
                        .padding(.horizontal, 16)
                }

                SpotSubmitButton(isEnabled: viewModel.canSubmit, action: viewModel.submit)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 32)
            }
            .padding(.top, 4)
        }
    }

    private var header: some View {
        HStack {
            Button(action: viewModel.retake) {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                    Text("Retake")
                }
                .font(.subheadline.weight(.medium))
                .foregroundColor(AppColor.textMuted)
            }
            Spacer()
            Text("Spot a car")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(AppColor.textMain)
            Spacer()
            // Balances the "Retake" button so the title stays centered.
            Color.clear.frame(width: 56, height: 1)
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }
}

#Preview {
    ZStack {
        AppColor.background.ignoresSafeArea()
        CarConfirmationView(
            viewModel: CameraSpottingViewModel(),
            image: UIImage(systemName: "car.side.fill") ?? UIImage()
        )
    }
}
