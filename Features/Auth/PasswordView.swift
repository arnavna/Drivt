import SwiftUI

/// Password entry for an email that already has an account. Night Drive
/// themed, pushed from EmailEntryView once `email_exists` returns true.
struct PasswordView: View {
    let email: String

    @EnvironmentObject private var auth: AuthService

    @State private var password = ""
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 24) {
            VStack(spacing: 8) {
                Text("Welcome back")
                    .font(.system(size: 28, weight: .semibold, design: .rounded))
                    .foregroundColor(AppColor.textMain)

                Text(email)
                    .font(.subheadline)
                    .foregroundColor(AppColor.textMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            AuthTextField(
                placeholder: "Password",
                text: $password,
                isSecure: true,
                textContentType: .password
            )

            NavigationLink("Forgot password?") {
                ForgotPasswordView(email: email)
            }
            .font(.footnote)
            .foregroundColor(AppColor.brakeOrange)
            .frame(maxWidth: .infinity, alignment: .trailing)

            Button(action: signIn) {
                if isSubmitting {
                    ProgressView().tint(AppColor.textMain)
                } else {
                    Text("Sign In")
                        .fontWeight(.semibold)
                }
            }
            .frame(height: 48)
            .background(AppColor.brakeOrange)
            .foregroundColor(AppColor.textMain)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .disabled(password.isEmpty || isSubmitting)
            .opacity(password.isEmpty ? 0.5 : 1)

            Spacer()
        }
        .padding(.horizontal, 24)
        .padding(.top, 32)
        .background(AppColor.background.ignoresSafeArea())
        .alert(
            "Sign in failed",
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

    private func signIn() {
        Task {
            isSubmitting = true
            defer { isSubmitting = false }
            do {
                try await auth.signIn(email: email, password: password)
                // On success, RootView swaps to onboarding/tabs via the published session.
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
