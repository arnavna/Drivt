import SwiftUI

/// Enter the 6-digit code from the "Confirm signup" email to activate a
/// brand-new email/password account. Pushed from SignUpView once `signUp`
/// reports the account needs confirmation. On success `verifyOTP` establishes
/// a session and RootView routes into onboarding/tabs on its own, so there's no
/// manual navigation here. Night Drive themed.
struct EmailVerificationView: View {
    let email: String

    @EnvironmentObject private var auth: AuthService

    @State private var code = ""
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    @State private var resendState: ResendState = .idle
    @State private var canResend = true
    @State private var cooldownTask: Task<Void, Never>?

    private enum ResendState: Equatable {
        case idle, sending, sent
    }

    private static let resendCooldown: Duration = .seconds(30)

    var body: some View {
        VStack(spacing: 24) {
            VStack(spacing: 8) {
                Text("Verify your email")
                    .font(.system(size: 28, weight: .semibold, design: .rounded))
                    .foregroundColor(AppColor.textMain)

                Text("Enter the 6-digit code we sent to \(email).")
                    .font(.subheadline)
                    .foregroundColor(AppColor.textMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 8) {
                AuthTextField(
                    placeholder: "6-digit code",
                    text: $code,
                    keyboardType: .numberPad,
                    textContentType: .oneTimeCode
                )
                .onChange(of: code) { _, newValue in
                    // Keep it to at most 6 digits; clear a stale error as they retype.
                    let digits = String(newValue.filter(\.isNumber).prefix(6))
                    if digits != newValue { code = digits }
                    if errorMessage != nil { errorMessage = nil }
                }

                if let errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundColor(AppColor.brakeOrange)
                }
            }

            Button(action: verify) {
                if isSubmitting {
                    ProgressView().tint(AppColor.textMain)
                } else {
                    Text("Verify")
                        .fontWeight(.semibold)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .background(AppColor.brakeOrange)
            .foregroundColor(AppColor.textMain)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .disabled(!canVerify || isSubmitting)
            .opacity(canVerify ? 1 : 0.5)

            resendSection

            Spacer()
        }
        .padding(.horizontal, 24)
        .padding(.top, 32)
        .background(AppColor.background.ignoresSafeArea())
        .onDisappear { cooldownTask?.cancel() }
    }

    @ViewBuilder
    private var resendSection: some View {
        switch resendState {
        case .idle, .sending:
            Button(action: resend) {
                if resendState == .sending {
                    ProgressView().tint(AppColor.brakeOrange)
                } else {
                    Text("Didn't get a code? Send again")
                }
            }
            .font(.footnote)
            .foregroundColor(AppColor.brakeOrange)
            .disabled(resendState == .sending)

        case .sent:
            VStack(spacing: 8) {
                Text("Sent a new code to \(email).")
                    .font(.footnote)
                    .foregroundColor(AppColor.successGreen)

                Button("Send again") { resend() }
                    .font(.footnote)
                    .foregroundColor(canResend ? AppColor.brakeOrange : AppColor.textFaint)
                    .disabled(!canResend)
            }
        }
    }

    private var canVerify: Bool {
        code.count == 6
    }

    private func verify() {
        Task {
            isSubmitting = true
            defer { isSubmitting = false }
            do {
                try await auth.verifyEmailSignup(email: email, code: code)
                // Session (and the trigger-created profiles row) exist now
                // that the account is confirmed — safe to write referrer_id.
                await ReferralService.consumePendingReferrer()
                // Success: RootView swaps to onboarding/tabs via the published session.
            } catch {
                errorMessage = "That code didn't check out. Request a new one and try again."
            }
        }
    }

    private func resend() {
        guard canResend else { return }
        resendState = .sending
        canResend = false
        Task {
            do {
                try await auth.resendSignupCode(email: email)
                resendState = .sent
                startResendCooldown()
            } catch {
                errorMessage = error.localizedDescription
                resendState = .idle
                canResend = true
            }
        }
    }

    private func startResendCooldown() {
        cooldownTask?.cancel()
        cooldownTask = Task {
            try? await Task.sleep(for: Self.resendCooldown)
            guard !Task.isCancelled else { return }
            canResend = true
        }
    }
}
