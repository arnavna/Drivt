import SwiftUI

/// Password reset via emailed code (no deep-link handling needed): request a
/// code, verify it, then set a new password. Night Drive themed, pushed from
/// PasswordView.
struct ForgotPasswordView: View {
    let email: String

    @EnvironmentObject private var auth: AuthService

    @State private var stage: Stage = .requestCode
    @State private var code = ""
    @State private var newPassword = ""
    @State private var confirmPassword = ""
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    private enum Stage {
        case requestCode
        case enterCodeAndPassword
    }

    var body: some View {
        VStack(spacing: 24) {
            header

            switch stage {
            case .requestCode:
                requestCodeForm
            case .enterCodeAndPassword:
                resetForm
            }

            Spacer()
        }
        .padding(.horizontal, 24)
        .padding(.top, 32)
        .background(AppColor.background.ignoresSafeArea())
        .alert(
            "Something went wrong",
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var header: some View {
        VStack(spacing: 8) {
            Text("Reset your password")
                .font(.system(size: 28, weight: .semibold, design: .rounded))
                .foregroundColor(AppColor.textMain)

            Text(email)
                .font(.subheadline)
                .foregroundColor(AppColor.textMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var requestCodeForm: some View {
        VStack(spacing: 24) {
            Text("We'll email you a 6-digit code.")
                .font(.subheadline)
                .foregroundColor(AppColor.textMuted)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: requestCode) {
                if isSubmitting {
                    ProgressView().tint(AppColor.textMain)
                } else {
                    Text("Send Code")
                        .fontWeight(.semibold)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .background(AppColor.brakeOrange)
            .foregroundColor(AppColor.textMain)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .disabled(isSubmitting)
        }
    }

    private var resetForm: some View {
        VStack(spacing: 12) {
            Text("Enter the code we sent to \(email) and choose a new password.")
                .font(.subheadline)
                .foregroundColor(AppColor.textMuted)
                .frame(maxWidth: .infinity, alignment: .leading)

            AuthTextField(
                placeholder: "6-digit code",
                text: $code,
                keyboardType: .numberPad
            )
            AuthTextField(
                placeholder: "New password",
                text: $newPassword,
                isSecure: true,
                textContentType: .newPassword
            )
            AuthTextField(
                placeholder: "Confirm new password",
                text: $confirmPassword,
                isSecure: true,
                textContentType: .newPassword
            )

            Button(action: resetPassword) {
                if isSubmitting {
                    ProgressView().tint(AppColor.textMain)
                } else {
                    Text("Reset Password")
                        .fontWeight(.semibold)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .background(AppColor.brakeOrange)
            .foregroundColor(AppColor.textMain)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .disabled(!canResetPassword || isSubmitting)
            .opacity(canResetPassword ? 1 : 0.5)

            Button("Didn't get a code? Send again") {
                requestCode()
            }
            .font(.footnote)
            .foregroundColor(AppColor.brakeOrange)
        }
    }

    private var canResetPassword: Bool {
        !code.isEmpty && !newPassword.isEmpty && newPassword == confirmPassword
    }

    private func requestCode() {
        Task {
            isSubmitting = true
            defer { isSubmitting = false }
            do {
                try await auth.requestPasswordReset(email: email)
                stage = .enterCodeAndPassword
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func resetPassword() {
        Task {
            isSubmitting = true
            defer { isSubmitting = false }
            do {
                guard newPassword == confirmPassword else {
                    errorMessage = "Passwords don't match."
                    return
                }
                try await auth.verifyPasswordResetCode(email: email, code: code)
                try await auth.updatePassword(newPassword)
                // RootView drops `isRecoveringPassword` and routes into
                // onboarding/tabs via the published session.
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
