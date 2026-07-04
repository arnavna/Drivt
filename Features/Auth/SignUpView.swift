import SwiftUI

/// Password creation for a brand-new email. Night Drive themed, pushed from
/// EmailEntryView once `email_exists` returns false.
struct SignUpView: View {
    let email: String

    @EnvironmentObject private var auth: AuthService

    @State private var password = ""
    @State private var confirmPassword = ""
    @State private var isSubmitting = false
    @State private var errorMessage: String?
    @State private var confirmationRequired = false

    var body: some View {
        VStack(spacing: 24) {
            VStack(spacing: 8) {
                Text("Create your account")
                    .font(.system(size: 28, weight: .semibold, design: .rounded))
                    .foregroundColor(AppColor.textMain)

                Text(email)
                    .font(.subheadline)
                    .foregroundColor(AppColor.textMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if confirmationRequired {
                Text("Check \(email) to confirm your account, then come back and sign in.")
                    .font(.subheadline)
                    .foregroundColor(AppColor.successGreen)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(spacing: 12) {
                    AuthTextField(
                        placeholder: "Password",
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

                Button(action: signUp) {
                    if isSubmitting {
                        ProgressView().tint(AppColor.textMain)
                    } else {
                        Text("Sign Up")
                            .fontWeight(.semibold)
                    }
                }
                .frame(height: 48)
                .background(AppColor.brakeOrange)
                .foregroundColor(AppColor.textMain)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .disabled(!canSubmit || isSubmitting)
                .opacity(canSubmit ? 1 : 0.5)
            }

            Spacer()
        }
        .padding(.horizontal, 24)
        .padding(.top, 32)
        .background(AppColor.background.ignoresSafeArea())
        .alert(
            "Sign up failed",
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

    private var canSubmit: Bool {
        !password.isEmpty && password == confirmPassword
    }

    private func signUp() {
        Task {
            isSubmitting = true
            defer { isSubmitting = false }
            do {
                guard password == confirmPassword else {
                    errorMessage = "Passwords don't match."
                    return
                }
                switch try await auth.signUp(email: email, password: password) {
                case .signedIn:
                    // RootView swaps to OnboardingView via the published session.
                    break
                case .confirmationRequired:
                    confirmationRequired = true
                }
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
