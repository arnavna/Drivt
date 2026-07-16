import SwiftUI

/// Enter the 6-digit code from the "Confirm signup" email to activate a
/// brand-new email/password account. Pushed from SignUpView once `signUp`
/// reports the account needs confirmation. On success `verifyOTP` establishes
/// a session and RootView routes into onboarding/tabs on its own, so there's no
/// manual navigation here. Pure black, high-contrast restyle to match Step 1.
struct EmailVerificationView: View {
    let email: String
    @Binding var path: [AuthRoute]

    @EnvironmentObject private var auth: AuthService

    @State private var code = ""
    @State private var isSubmitting = false
    @State private var errorMessage: String?
    @State private var showInvalidCodeAlert = false

    @State private var resendState: ResendState = .idle
    @State private var canResend = true
    @State private var secondsRemaining = 0
    @State private var cooldownTask: Task<Void, Never>?
    @State private var showResendConfirmation = false

    @FocusState private var codeFieldFocused: Bool

    private enum ResendState: Equatable {
        case idle, sending
    }

    private static let resendCooldownSeconds = 60

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
                .onTapGesture { codeFieldFocused = false }

            VStack(spacing: 32) {
                header

                heroIcon

                codeField

                if let errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundColor(AppColor.brakeOrange)
                }

                continueButton

                resendLink

                Spacer()
            }
            .padding(.horizontal, 24)
            .padding(.top, 48)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button {
                    path.removeLast()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.body.weight(.semibold))
                        .foregroundColor(.white)
                        .padding(.leading, 6)
                }
            }
        }
        .alert(
            "Invalid Verification Code",
            isPresented: $showInvalidCodeAlert
        ) {
            Button("OK", role: .cancel) {
                code = ""
                codeFieldFocused = true
            }
        } message: {
            Text("The code you entered is incorrect. Please try again.")
        }
        .alert(
            "Code sent",
            isPresented: $showResendConfirmation
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("We have sent a new 6-digit verification code.")
        }
        .onDisappear { cooldownTask?.cancel() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Check your inbox.")
                .font(.system(size: 32, weight: .black, design: .rounded))
                .foregroundColor(.white)
                .fixedSize(horizontal: false, vertical: true)

            (
                Text("We sent you a 6-digit verification code to ")
                    .foregroundColor(.white)
                + Text(email)
                    .foregroundColor(AppColor.brakeOrange)
            )
            .font(.headline)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var heroIcon: some View {
        Image(systemName: "envelope.badge.shield.half.filled")
            .font(.system(size: 80))
            .foregroundColor(AppColor.brakeOrange)
            .shadow(color: AppColor.brakeOrange.opacity(0.2), radius: 10, x: 0, y: 5)
            .padding(.vertical, 8)
    }

    private var codeField: some View {
        VStack(spacing: 8) {
            TextField(
                "",
                text: $code,
                prompt: Text("6-digit code").foregroundColor(.white.opacity(0.35))
            )
            .keyboardType(.numberPad)
            .textContentType(.oneTimeCode)
            .multilineTextAlignment(.center)
            .focused($codeFieldFocused)
            .foregroundColor(.white)
            .font(.title2.weight(.semibold))
            .padding(.vertical, 10)
            .background(Color.clear)
            .onChange(of: code) { _, newValue in
                let digits = String(newValue.filter(\.isNumber).prefix(6))
                if digits != newValue { code = digits }
                if errorMessage != nil { errorMessage = nil }
            }

            Rectangle()
                .fill(codeFieldFocused ? AppColor.brakeOrange : Color.white.opacity(0.25))
                .frame(height: 1.5)
                .shadow(
                    color: codeFieldFocused ? AppColor.brakeOrange.opacity(0.6) : .clear,
                    radius: 6
                )
        }
        .animation(.easeInOut(duration: 0.2), value: codeFieldFocused)
    }

    private var continueButton: some View {
        Button(action: verify) {
            if isSubmitting {
                ProgressView().tint(.white)
            } else {
                Text("Continue")
                    .font(.body.weight(.bold))
                    .foregroundColor(.white)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 52)
        .background(AppColor.brakeOrange)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .disabled(!canVerify || isSubmitting)
        .opacity(canVerify ? 1 : 0.5)
    }

    private var resendLink: some View {
        Button(action: resend) {
            if resendState == .sending {
                ProgressView().tint(.white.opacity(0.6))
            } else if !canResend {
                Text("Resend code in \(secondsRemaining)s")
                    .font(.footnote.weight(.medium))
                    .foregroundColor(.white.opacity(0.4))
            } else {
                Text("Didn't get it? Resend code")
                    .font(.footnote.weight(.medium))
                    .foregroundColor(.white.opacity(0.6))
            }
        }
        .disabled(!canResend || resendState == .sending)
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
                debugPrint("EmailVerificationView.verify failed:", error)
                showInvalidCodeAlert = true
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
                resendState = .idle
                showResendConfirmation = true
                startResendCooldown()
            } catch {
                debugPrint("EmailVerificationView.resend failed:", error)
                errorMessage = error.localizedDescription
                resendState = .idle
                canResend = true
            }
        }
    }

    private func startResendCooldown() {
        cooldownTask?.cancel()
        secondsRemaining = Self.resendCooldownSeconds
        cooldownTask = Task {
            while secondsRemaining > 0 {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                secondsRemaining -= 1
            }
            canResend = true
        }
    }
}
