import SwiftUI

/// The confirm/edit step of the spotting flow — photo up top, the AI's
/// guess, then editable fields and the submit button. This is the
/// "social post composer meets game submission screen" surface from the
/// product brief: one photo-led screen, not a generic form.
struct CarConfirmationView: View {
    @ObservedObject var viewModel: CameraSpottingViewModel
    let image: UIImage

    var body: some View {
        VStack(spacing: 0) {
            // Fixed outside the ScrollView, not as its first child — a
            // ScrollView's own pan gesture recognizer can eat quick taps on
            // content pinned right at its top edge (compare CarCropView's
            // "Retake", which sits in a plain VStack footer and has never
            // had this problem). That's what made this button a no-op
            // specifically when no auto-popping mismatch alert was around
            // to serve as an alternate, non-scrolled retake path.
            header

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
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
                        locationLabel: $viewModel.locationLabel,
                        makeOptions: viewModel.makeOptions,
                        colorOptions: viewModel.colorOptions
                    )
                    .padding(.horizontal, 16)

                    if let mismatchReason = viewModel.mismatchReason {
                        SpotRetakeRequiredBanner(reason: mismatchReason, onRetake: viewModel.retake)
                            .padding(.horizontal, 16)
                    } else if viewModel.isLikelyScreenPhoto {
                        SpotScreenPhotoWarningBanner(onRetake: viewModel.retake)
                            .padding(.horizontal, 16)
                    } else if viewModel.claimStatus != .notClaimed {
                        SpotAlreadyClaimedBanner(claimStatus: viewModel.claimStatus)
                            .padding(.horizontal, 16)
                    } else {
                        SpotPointsBanner(status: viewModel.effectiveVerificationStatus, earnsPoints: viewModel.earnsPoints)
                            .padding(.horizontal, 16)
                    }

                    SpotSubmitButton(isEnabled: viewModel.canSubmit && !viewModel.requiresRetake, action: viewModel.submit)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 32)
                }
                .padding(.top, 4)
            }
        }
        .onAppear {
            // Catches toy_or_model/not_car, which are already known the
            // moment this screen appears (no edit needed to trigger them) —
            // onChange below only catches retake-requiring edits made
            // *after* the screen is up.
            if viewModel.requiresRetake { viewModel.isShowingRetakeAlert = true }
        }
        .onChange(of: viewModel.requiresRetake) { _, newValue in
            if newValue { viewModel.isShowingRetakeAlert = true }
        }
        .alert(
            "That entry doesn't match the car in the image.",
            isPresented: $viewModel.isShowingRetakeAlert
        ) {
            Button("Retake photo", action: viewModel.retake)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Please take another photo to verify this spot.")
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
                .padding(.vertical, 8)
                .contentShape(Rectangle())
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
