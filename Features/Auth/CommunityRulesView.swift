import SwiftUI

/// Full-screen gate shown once, immediately after onboarding completes.
/// The user must tap "I Agree" to enter the app — there is no dismiss or
/// back path. `onAgree` is the single exit; callers persist the flag and
/// route into `RootTabView`.
///
/// Supabase sync hook: when a `user_settings.has_agreed_to_rules` column
/// is added via migration, call `UserSettingsService.syncRulesAgreement()`
/// inside `onAgree` before flipping the local flag.
struct CommunityRulesView: View {
    let onAgree: () -> Void

    var body: some View {
        ZStack(alignment: .bottom) {
            AppColor.background.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    header
                    rulesCard(
                        icon: "checkmark.circle.fill",
                        tint: AppColor.successGreen,
                        title: "We welcome",
                        items: doItems
                    )
                    rulesCard(
                        icon: "exclamationmark.triangle.fill",
                        tint: AppColor.amber,
                        title: "Safety first",
                        items: safetyItems
                    )
                    rulesCard(
                        icon: "xmark.circle.fill",
                        tint: AppColor.brakeOrange,
                        title: "Community conduct",
                        items: conductItems
                    )
                    // Bottom padding so the fixed footer never occludes the
                    // last rule item on shorter devices.
                    Color.clear.frame(height: 100)
                }
                .padding(.horizontal, 24)
                .padding(.top, 56)
            }

            // Fixed footer — stays above the scroll content at all times so
            // the CTA is always reachable without scrolling to the very end.
            footer
        }
        .ignoresSafeArea(edges: .bottom)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Community\nStandards.")
                .font(.system(size: 34, weight: .black, design: .rounded))
                .foregroundColor(AppColor.textMain)

            Text("Read these before joining.")
                .font(.title3.weight(.medium))
                .foregroundColor(AppColor.textMuted)
        }
    }

    private func rulesCard(
        icon: String,
        tint: Color,
        title: String,
        items: [String]
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(tint)
                Text(title)
                    .font(.headline.weight(.bold))
                    .foregroundColor(AppColor.textMain)
            }

            VStack(alignment: .leading, spacing: 10) {
                ForEach(items, id: \.self) { item in
                    HStack(alignment: .top, spacing: 10) {
                        Circle()
                            .fill(tint.opacity(0.4))
                            .frame(width: 5, height: 5)
                            .padding(.top, 8)
                        Text(item)
                            .font(.subheadline)
                            .foregroundColor(AppColor.textMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColor.surface)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(AppColor.border, lineWidth: 1)
        )
    }

    private var footer: some View {
        VStack(spacing: 0) {
            // Fade gradient above the button so scroll content blends out
            // rather than hard-cutting against the solid footer background.
            LinearGradient(
                colors: [AppColor.background.opacity(0), AppColor.background],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 32)
            .allowsHitTesting(false)

            VStack(spacing: 12) {
                Text("By tapping I Agree you confirm that you have read and accept these community standards.")
                    .font(.caption)
                    .foregroundColor(AppColor.textFaint)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 8)

                Button(action: onAgree) {
                    Text("I Agree")
                        .font(.body.weight(.bold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background(AppColor.brakeOrange)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 36)
            .background(AppColor.background)
        }
    }

    private let doItems = [
        "Spot real cars you encounter on the street, at shows, or in the wild.",
        "Respect other members and their vehicles.",
        "Share genuine enthusiasm, knowledge, and car culture.",
        "Keep your profile honest and your spotted content original."
    ]

    private let safetyItems = [
        "Do not use Drivt while driving or near moving vehicles.",
        "Do not trespass property for the purpose of a game.",
        "Do not distract drivers or impede traffic.",
        "Do not confront, follow, or intimidate vehicle owners while spotting."
    ]

    private let conductItems = [
        "Post fabricated, stolen, or misleading spot content.",
        "Harass, bully, or demean other members."
    ]
}

#Preview {
    CommunityRulesView(onAgree: {})
}
