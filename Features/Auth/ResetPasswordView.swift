import SwiftUI

/// Presented by RootView as a full-screen cover once a password-recovery deep
/// link has been detected (AuthService.isRecoveringPassword, set by
/// handlePasswordRecoveryLink — see RootView for why presentation is decoupled
/// from that flag rather than a direct branch on it). All that's left here is
/// to actually save a new password. Night Drive themed.
struct ResetPasswordView: View {
    @EnvironmentObject private var auth: AuthService
    @Environment(\.dismiss) private var dismiss

    @State private var password = ""
    @State private var confirmPassword = ""
    @State private var isSubmitting = false
    @State private var errorMessage: String?
    @State private var didSucceed = false

    var body: some View {
        VStack(spacing: 24) {
            VStack(spacing: 8) {
                Text("Reset your password")
                    .font(.system(size: 28, weight: .semibold, design: .rounded))
                    .foregroundColor(AppColor.textMain)

                Text("Choose a new password for your account.")
                    .font(.subheadline)
                    .foregroundColor(AppColor.textMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(spacing: 12) {
                AuthTextField(
                    placeholder: "New password",
                    text: $password,
                    isSecure: true,
                    textContentType: .newPassword
                )
                AuthTextField(
                    placeholder: "Confirm password",
                    text: $confirmPassword,
                    isSecure: true,
                    textContentType: .newPassword
                )
            }

            Button(action: updatePassword) {
                if isSubmitting {
                    ProgressView().tint(AppColor.textMain)
                } else {
                    Text("Update Password")
                        .fontWeight(.semibold)
                }
            }
            .frame(height: 48)
            .background(AppColor.brakeOrange)
            .foregroundColor(AppColor.textMain)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .disabled(!canSubmit || isSubmitting)
            .opacity(canSubmit ? 1 : 0.5)

            Spacer()
        }
        .padding(.horizontal, 24)
        .padding(.top, 48)
        .background(AppColor.background.ignoresSafeArea())
        .alert(
            "Couldn't update password",
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .alert("Password updated", isPresented: $didSucceed) {
            Button("Continue") { dismiss() }
        } message: {
            Text("Your password has been updated. You're signed in.")
        }
    }

    private var canSubmit: Bool {
        !password.isEmpty && password == confirmPassword
    }

    private func updatePassword() {
        Task {
            isSubmitting = true
            defer { isSubmitting = false }
            do {
                guard password == confirmPassword else {
                    errorMessage = "Passwords don't match."
                    return
                }
                try await auth.updatePassword(password)
                // The session from the recovery link is still valid, so
                // dismissing this cover reveals onboarding/tabs underneath
                // rather than forcing a fresh sign-in.
                didSucceed = true
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
