import SwiftUI
import Auth

/// Create-account screen: Email, Password, Confirm Password. Night Drive
/// themed, pushed from WelcomeView.
struct SignUpView: View {
    @Binding var path: [AuthRoute]

    @EnvironmentObject private var auth: AuthService

    @State private var email = ""
    @State private var password = ""
    @State private var confirmPassword = ""
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 24) {
            VStack(spacing: 8) {
                Text("Create your account")
                    .font(.system(size: 28, weight: .semibold, design: .rounded))
                    .foregroundColor(AppColor.textMain)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(spacing: 12) {
                AuthTextField(
                    placeholder: "Email",
                    text: $email,
                    keyboardType: .emailAddress,
                    textContentType: .username
                )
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

    private var normalizedEmail: String {
        email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var canSubmit: Bool {
        !normalizedEmail.isEmpty && !password.isEmpty && password == confirmPassword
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
                switch try await auth.signUp(email: normalizedEmail, password: password) {
                case .signedIn:
                    // Session (and the trigger-created profiles row) exist
                    // immediately — safe to write referrer_id now.
                    await ReferralService.consumePendingReferrer()
                    // RootView swaps to OnboardingView via the published session.
                    break
                case .confirmationRequired:
                    // Push the OTP screen — the account isn't active until the
                    // emailed code is verified, so it can't reach Home yet.
                    path.append(.verifyEmail(normalizedEmail))
                case .emailInUse:
                    // No confirmation email was sent for this — Supabase
                    // silently no-ops signUp for an already-registered
                    // address instead of erroring, so this is the only
                    // signal we get. Surface it instead of leaving the user
                    // waiting on a code that's never coming.
                    errorMessage = "An account with this email already exists. Please sign in instead."
                }
            } catch let error as AuthError {
                if case .api(_, let errorCode, _, _) = error, errorCode == .emailExists {
                    errorMessage = "This email is already registered. Please sign in instead."
                } else {
                    errorMessage = error.localizedDescription
                }
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
