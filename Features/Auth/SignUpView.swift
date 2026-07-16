import SwiftUI
import Auth
import AuthenticationServices
import GoogleSignIn
import GoogleSignInSwift

/// Create-account flow, Step 1: Email Entry. Pure black, high-energy
/// restyle — pushed from WelcomeView. Password/confirm steps come later;
/// "Continue" is a placeholder until Step 2 exists.
struct SignUpView: View {
    @Binding var path: [AuthRoute]

    @EnvironmentObject private var auth: AuthService

    @State private var email = ""
    @State private var isEmailFocused = false
    @State private var isCheckingEmail = false
    @State private var isSigningInWithApple = false
    @State private var isSigningInWithGoogle = false
    @State private var showEmailInUseAlert = false
    @State private var errorMessage: String?

    @FocusState private var emailFieldFocused: Bool

    var body: some View {
        VStack(spacing: 32) {
            header

            emailField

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
        .alert(
            "Email already registered",
            isPresented: $showEmailInUseAlert
        ) {
            Button("Sign In") { path = [.signIn] }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This email is already registered. Would you like to sign in instead?")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Let's get started.")
                .font(.system(size: 32, weight: .black, design: .rounded))
                .foregroundColor(.white)
                .fixedSize(horizontal: false, vertical: true)

            Text("First, enter your email address.")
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
            .focused($emailFieldFocused)
            .foregroundColor(.white)
            .padding(.vertical, 10)
            .background(Color.clear)

            Rectangle()
                .fill(emailFieldFocused ? AppColor.brakeOrange : Color.white.opacity(0.25))
                .frame(height: 1.5)
                .shadow(
                    color: emailFieldFocused ? AppColor.brakeOrange.opacity(0.6) : .clear,
                    radius: 6
                )
        }
        .animation(.easeInOut(duration: 0.2), value: emailFieldFocused)
    }

    private var continueButton: some View {
        Button {
            continueTapped()
        } label: {
            SwiftUI.Group {
                if isCheckingEmail {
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
        .disabled(!canContinue || isCheckingEmail)
        .opacity(canContinue ? 1 : 0.5)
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
                    signUpWithGoogle()
                } label: {
                    HStack(spacing: 8) {
                        Image("google-icon")
                            .renderingMode(.original)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 18, height: 18)
                        Text("Sign Up with Google")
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
                    signUpWithApple()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "apple.logo")
                            .font(.body.weight(.semibold))
                        Text("Sign Up with Apple")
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

    private var canContinue: Bool {
        !normalizedEmail.isEmpty
    }

    private func continueTapped() {
        guard isValidEmail(normalizedEmail) else {
            errorMessage = "Enter a valid email address."
            return
        }
        Task {
            isCheckingEmail = true
            defer { isCheckingEmail = false }
            do {
                let providers = try await auth.authProviders(for: normalizedEmail)
                if providers.isEmpty {
                    path.append(.createPassword(email: normalizedEmail))
                } else {
                    showEmailInUseAlert = true
                }
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func isValidEmail(_ email: String) -> Bool {
        let pattern = #"^\S+@\S+\.\S+$"#
        return email.range(of: pattern, options: .regularExpression) != nil
    }

    private func signUpWithApple() {
        Task {
            isSigningInWithApple = true
            defer { isSigningInWithApple = false }
            do {
                try await auth.signInWithApple()
                await ReferralService.consumePendingReferrer()
                // On success, RootView swaps to onboarding/tabs via the published session.
            } catch let error as ASAuthorizationError where error.code == .canceled {
                // User dismissed the Apple sheet — not an error worth surfacing.
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func signUpWithGoogle() {
        Task {
            isSigningInWithGoogle = true
            defer { isSigningInWithGoogle = false }
            do {
                try await auth.signInWithGoogle()
                await ReferralService.consumePendingReferrer()
                // On success, RootView swaps to onboarding/tabs via the published session.
            } catch let error as GIDSignInError where error.code == .canceled {
                // User dismissed the Google sheet — not an error worth surfacing.
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

#Preview {
    NavigationStack {
        SignUpView(path: .constant([]))
            .environmentObject(AuthService())
    }
    .preferredColorScheme(.dark)
}

/// Restores the interactive edge-swipe-to-pop gesture, which iOS disables
/// whenever a screen supplies a custom leading toolbar item (as SignUpView's
/// back chevron does) instead of the default back button.
extension UINavigationController: UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        return viewControllers.count > 1
    }
}
