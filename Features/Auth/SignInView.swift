import SwiftUI
import Auth
import GoogleSignIn
import GoogleSignInSwift

/// Sign-in screen: Email, Password, Forgot Password, and a Google fallback.
/// Night Drive themed, pushed from WelcomeView.
///
/// The Google edge case: a Google-only account has no password, so a random
/// password submitted here comes back as `.invalidCredentials` same as a
/// genuine typo. On that error we check `get_auth_providers` — if the email
/// resolves to a Google-only identity, we tell the user to use Google instead
/// of leaving them retrying a password that was never set.
struct SignInView: View {
    @Binding var path: [AuthRoute]

    @EnvironmentObject private var auth: AuthService

    @State private var email = ""
    @State private var password = ""
    @State private var isSubmitting = false
    @State private var isSigningInWithGoogle = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 24) {
            VStack(spacing: 8) {
                Text("Welcome back")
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
                    textContentType: .password
                )
            }

            NavigationLink("Forgot password?", value: AuthRoute.forgotPassword(normalizedEmail))
                .font(.footnote)
                .foregroundColor(AppColor.brakeOrange)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .disabled(normalizedEmail.isEmpty)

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
            .disabled(!canSubmit || isSubmitting)
            .opacity(canSubmit ? 1 : 0.5)

            googleFallbackSection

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

    private var normalizedEmail: String {
        email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var canSubmit: Bool {
        !normalizedEmail.isEmpty && !password.isEmpty
    }

    @ViewBuilder
    private var googleFallbackSection: some View {
        VStack(spacing: 16) {
            HStack {
                Rectangle().fill(AppColor.border).frame(height: 1)
                Text("or")
                    .font(.footnote)
                    .foregroundColor(AppColor.textFaint)
                Rectangle().fill(AppColor.border).frame(height: 1)
            }

            if isSigningInWithGoogle {
                ProgressView()
                    .controlSize(.large)
                    .tint(AppColor.brakeOrange)
                    .frame(height: 48)
            } else {
                GoogleSignInButton(
                    scheme: .dark,
                    style: .wide,
                    action: signInWithGoogle
                )
                .frame(height: 48)
            }
        }
    }

    private func signIn() {
        Task {
            isSubmitting = true
            defer { isSubmitting = false }
            do {
                try await auth.signIn(email: normalizedEmail, password: password)
                // Signing in (as opposed to signing up) never attributes a
                // referrer — clear any pending one so it can't wrongly stick
                // around for a later signup on this device.
                ReferralService.clearPendingReferrer()
                // On success, RootView swaps to onboarding/tabs via the published session.
            } catch let error as AuthError {
                if case .api(_, let errorCode, _, _) = error, errorCode == .invalidCredentials {
                    await handleInvalidCredentials()
                } else {
                    errorMessage = error.localizedDescription
                }
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func handleInvalidCredentials() async {
        do {
            let providers = try await auth.authProviders(for: normalizedEmail)
            if providers == ["google"] {
                errorMessage = "This account uses Google Sign-In. Please tap \"Continue with Google\" to log in."
                return
            }
        } catch {
            // Fall through to the generic message below — the lookup failing
            // shouldn't hide the original sign-in failure.
        }
        errorMessage = "Incorrect email or password."
    }

    private func signInWithGoogle() {
        Task {
            isSigningInWithGoogle = true
            defer { isSigningInWithGoogle = false }
            do {
                try await auth.signInWithGoogle()
                // On success, RootView swaps to onboarding/tabs via the published session.
            } catch let error as GIDSignInError where error.code == .canceled {
                // User dismissed the Google sheet — not an error worth surfacing.
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
