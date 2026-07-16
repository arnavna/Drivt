import SwiftUI
import Auth
import AuthenticationServices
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
    @State private var isPasswordVisible = false
    @State private var isSubmitting = false
    @State private var isSigningInWithApple = false
    @State private var isSigningInWithGoogle = false
    @State private var errorMessage: String?
    @State private var showForgotPassword = false

    @FocusState private var focusedField: Field?

    private enum Field {
        case email, password
    }

    var body: some View {
        VStack(spacing: 32) {
            header

            VStack(spacing: 24) {
                emailField
                passwordField

                Button("Forgot password?") {
                    showForgotPassword = true
                }
                .font(.footnote.weight(.medium))
                .foregroundColor(AppColor.brakeOrange)
                .frame(maxWidth: .infinity, alignment: .trailing)
            }

            continueButton

            socialStack

            Spacer()
        }
        .padding(.horizontal, 24)
        .padding(.top, 48)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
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
        .sheet(isPresented: $showForgotPassword) {
            ForgotPasswordView(email: $email)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Welcome back")
                .font(.system(size: 32, weight: .black, design: .rounded))
                .foregroundColor(.white)
                .fixedSize(horizontal: false, vertical: true)

            Text("Enter your credentials again to log in.")
                .font(.title3.weight(.medium))
                .foregroundColor(.white.opacity(0.6))
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .layoutPriority(1)
    }

    private var emailField: some View {
        VStack(spacing: 8) {
            TextField(
                "",
                text: $email,
                prompt: Text("Email Address").foregroundColor(.white.opacity(0.35))
            )
            .keyboardType(.emailAddress)
            .textContentType(.username)
            .autocapitalization(.none)
            .autocorrectionDisabled()
            .focused($focusedField, equals: .email)
            .foregroundColor(.white)
            .padding(.vertical, 10)
            .background(Color.clear)

            Rectangle()
                .fill(focusedField == .email ? AppColor.brakeOrange : Color.white.opacity(0.25))
                .frame(height: 1.5)
                .shadow(
                    color: focusedField == .email ? AppColor.brakeOrange.opacity(0.6) : .clear,
                    radius: 6
                )
        }
        .animation(.easeInOut(duration: 0.2), value: focusedField)
    }

    private var passwordField: some View {
        VStack(spacing: 8) {
            HStack {
                if isPasswordVisible {
                    TextField(
                        "",
                        text: $password,
                        prompt: Text("Password").foregroundColor(.white.opacity(0.35))
                    )
                    .textContentType(.password)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .focused($focusedField, equals: .password)
                    .foregroundColor(.white)
                } else {
                    SecureField(
                        "",
                        text: $password,
                        prompt: Text("Password").foregroundColor(.white.opacity(0.35))
                    )
                    .textContentType(.password)
                    .focused($focusedField, equals: .password)
                    .foregroundColor(.white)
                }

                Button {
                    isPasswordVisible.toggle()
                } label: {
                    Image(systemName: isPasswordVisible ? "eye.slash" : "eye")
                        .foregroundColor(.white.opacity(0.5))
                }
            }
            .padding(.vertical, 10)
            .background(Color.clear)

            Rectangle()
                .fill(focusedField == .password ? AppColor.brakeOrange : Color.white.opacity(0.25))
                .frame(height: 1.5)
                .shadow(
                    color: focusedField == .password ? AppColor.brakeOrange.opacity(0.6) : .clear,
                    radius: 6
                )
        }
        .animation(.easeInOut(duration: 0.2), value: focusedField)
    }

    private var continueButton: some View {
        Button(action: signIn) {
            SwiftUI.Group {
                if isSubmitting {
                    ProgressView().tint(.white)
                } else {
                    Text("Continue")
                        .font(.body.weight(.bold))
                }
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(AppColor.brakeOrange)
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .disabled(!canSubmit || isSubmitting)
        .opacity(canSubmit ? 1 : 0.5)
    }

    private var socialStack: some View {
        VStack(spacing: 16) {
            HStack(spacing: 12) {
                Rectangle().fill(Color.white.opacity(0.15)).frame(height: 1)
                Text("or")
                    .font(.footnote)
                    .foregroundColor(.white.opacity(0.4))
                Rectangle().fill(Color.white.opacity(0.15)).frame(height: 1)
            }

            if isSigningInWithGoogle {
                ProgressView()
                    .tint(.black)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
            } else {
                Button {
                    signInWithGoogle()
                } label: {
                    HStack(spacing: 8) {
                        Image("google-icon")
                            .renderingMode(.original)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 18, height: 18)
                        Text("Sign in with Google")
                            .font(.body.weight(.bold))
                    }
                    .foregroundColor(.black)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                }
            }

            if isSigningInWithApple {
                ProgressView()
                    .tint(.black)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
            } else {
                Button {
                    signInWithApple()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "apple.logo")
                            .font(.body.weight(.semibold))
                        Text("Sign in with Apple")
                            .font(.body.weight(.bold))
                    }
                    .foregroundColor(.black)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                }
            }

            Text("Using Apple? Select \"Share My Email\" if you want to link this with an existing Google or Email account.")
                .font(.caption2)
                .foregroundColor(.white.opacity(0.35))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 4)
        }
    }

    private var normalizedEmail: String {
        email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var canSubmit: Bool {
        !normalizedEmail.isEmpty && !password.isEmpty
    }

    private func signInWithApple() {
        Task {
            isSigningInWithApple = true
            defer { isSigningInWithApple = false }
            do {
                try await auth.signInWithApple()
                // On success, RootView swaps to onboarding/tabs via the published session.
            } catch let error as ASAuthorizationError where error.code == .canceled {
                // User dismissed the Apple sheet — not an error worth surfacing.
            } catch {
                errorMessage = error.localizedDescription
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
