import SwiftUI

/// Password reset via emailed link: request a link, then wait for the user to
/// tap it — the app's `.onOpenURL` (AuthService.handlePasswordRecoveryLink)
/// catches the redirect and RootView swaps to ResetPasswordView from there.
/// Night Drive themed, pushed from SignInView.
struct ForgotPasswordView: View {
    let email: String

    @EnvironmentObject private var auth: AuthService

    @State private var isSubmitting = false
    @State private var linkSent = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 24) {
            header

            if linkSent {
                Text("We've sent a password reset link to your email. Please click the link in your email to reset your password.")
                    .font(.subheadline)
                    .foregroundColor(AppColor.textMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                requestLinkForm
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

    private var requestLinkForm: some View {
        VStack(spacing: 24) {
            Text("We'll email you a link to reset your password.")
                .font(.subheadline)
                .foregroundColor(AppColor.textMuted)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: sendLink) {
                if isSubmitting {
                    ProgressView().tint(AppColor.textMain)
                } else {
                    Text("Send Reset Link")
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

    private func sendLink() {
        Task {
            isSubmitting = true
            defer { isSubmitting = false }
            do {
                try await auth.requestPasswordReset(email: email)
                linkSent = true
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
