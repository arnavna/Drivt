import SwiftUI

/// Medium-detent bottom sheet shown the very first time a user opens the
/// Crew Map tab. Describes how the map works and surfaces the location-
/// sharing opt-in toggle so users can set their preference immediately,
/// without hunting through settings.
///
/// `onContinue(_ shareLocation: Bool)` is called when the user taps
/// Continue or dismisses the sheet. The caller is responsible for applying
/// the preference to the view model and persisting `hasSeenMapIntro`.
struct MapFeatureIntroView: View {
    /// Defaults to `true` — most users will want to participate, and the
    /// toggle is immediately visible, so opting out is one tap away.
    @State private var shareLocation: Bool
    let onContinue: (Bool) -> Void

    init(initialShareLocation: Bool = true, onContinue: @escaping (Bool) -> Void) {
        _shareLocation = State(initialValue: initialShareLocation)
        self.onContinue = onContinue
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            handle

            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    headerSection
                    featureList
                    locationToggle
                    continueButton
                }
                .padding(.horizontal, 24)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
        }
        .background(AppColor.background)
        .presentationDetents([.medium])
        .presentationDragIndicator(.hidden)
        .presentationBackground(AppColor.background)
    }

    private var handle: some View {
        Capsule()
            .fill(AppColor.textFaint.opacity(0.5))
            .frame(width: 36, height: 5)
            .frame(maxWidth: .infinity)
            .padding(.top, 12)
            .padding(.bottom, 4)
    }

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: "map.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(AppColor.teal)
                Text("Crew Map")
                    .font(.system(size: 26, weight: .black, design: .rounded))
                    .foregroundColor(AppColor.textMain)
            }
            Text("See where your crew is spotting in real time.")
                .font(.subheadline.weight(.medium))
                .foregroundColor(AppColor.textMuted)
        }
    }

    private var featureList: some View {
        VStack(alignment: .leading, spacing: 12) {
            featureRow(
                icon: "camera.fill",
                tint: AppColor.teal,
                text: "Live car spots dropped as pins by members near you."
            )
            featureRow(
                icon: "person.2.fill",
                tint: AppColor.garageBlue,
                text: "See which friends are active and where they're hunting."
            )
            featureRow(
                icon: "flag.checkered",
                tint: AppColor.brakeOrange,
                text: "Challenge activity bubbles up on the map during active games."
            )
        }
        .padding(14)
        .background(AppColor.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12).stroke(AppColor.border, lineWidth: 1)
        )
    }

    private func featureRow(icon: String, tint: Color, text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(tint)
                .frame(width: 24)
                .padding(.top, 1)
            Text(text)
                .font(.subheadline)
                .foregroundColor(AppColor.textMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var locationToggle: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Participate in Map Features")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(AppColor.textMain)
                Text("Share your location so spots and activity appear on friends' maps.")
                    .font(.caption)
                    .foregroundColor(AppColor.textFaint)
                    .fixedSize(horizontal: false, vertical: true)
                Text("This is not live location sharing.")
                    .font(.caption)
                    .foregroundColor(AppColor.textFaint.opacity(0.7))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            Toggle("", isOn: $shareLocation)
                .labelsHidden()
                .tint(AppColor.teal)
        }
        .padding(14)
        .background(AppColor.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12).stroke(AppColor.border, lineWidth: 1)
        )
    }

    private var continueButton: some View {
        Button {
            onContinue(shareLocation)
        } label: {
            Text("Continue")
                .font(.body.weight(.bold))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(AppColor.brakeOrange)
                .clipShape(RoundedRectangle(cornerRadius: 14))
        }
    }
}

#Preview {
    Color.black.ignoresSafeArea()
        .sheet(isPresented: .constant(true)) {
            MapFeatureIntroView(onContinue: { _ in })
        }
}
