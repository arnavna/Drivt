import SwiftUI
import GoogleSignIn
import GoogleSignInSwift

/// Signed-out landing screen: Create Account, Sign In, and Continue with
/// Google, each a clearly separate path (no shared "smart email" funnel).
/// Night Drive themed. Hosts the auth flow's single NavigationStack.
struct WelcomeView: View {
    @EnvironmentObject private var auth: AuthService
    @EnvironmentObject private var deepLinks: DeepLinkRouter

    @State private var isSigningIn = false
    @State private var errorMessage: String?
    @State private var path: [AuthRoute] = []

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 32) {
                Spacer()

                VStack(spacing: 8) {
                    Text("Apex")
                        .font(.system(size: 40, weight: .semibold, design: .rounded))
                        .foregroundColor(AppColor.textMain)

                    Text("Log your garage. Spot the rare ones.")
                        .font(.subheadline)
                        .foregroundColor(AppColor.textMuted)
                }

                Spacer()

                SwiftUI.Group {
                    if isSigningIn {
                        ProgressView()
                            .controlSize(.large)
                            .tint(AppColor.brakeOrange)
                            .frame(height: 48)
                    } else {
                        VStack(spacing: 16) {
                            GoogleSignInButton(
                                scheme: .dark,
                                style: .wide,
                                action: signInWithGoogle
                            )
                            .frame(height: 48)

                            HStack {
                                Rectangle().fill(AppColor.border).frame(height: 1)
                                Text("or")
                                    .font(.footnote)
                                    .foregroundColor(AppColor.textFaint)
                                Rectangle().fill(AppColor.border).frame(height: 1)
                            }

                            NavigationLink("Create Account", value: AuthRoute.signUp)
                                .frame(height: 48)
                                .background(AppColor.brakeOrange)
                                .foregroundColor(AppColor.textMain)
                                .fontWeight(.semibold)
                                .clipShape(RoundedRectangle(cornerRadius: 10))

                            NavigationLink("Sign In", value: AuthRoute.signIn)
                                .frame(height: 48)
                                .background(AppColor.surface)
                                .foregroundColor(AppColor.textMain)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10)
                                        .stroke(AppColor.border, lineWidth: 1)
                                )
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                    }
                }
                .padding(.horizontal, 32)
                .padding(.bottom, 48)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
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
            .navigationDestination(for: AuthRoute.self) { route in
                switch route {
                case .signUp:
                    SignUpView(path: $path)
                case .signIn:
                    SignInView(path: $path)
                case .verifyEmail(let email):
                    EmailVerificationView(email: email)
                case .forgotPassword(let email):
                    ForgotPasswordView(email: email)
                }
            }
        }
        .tint(AppColor.brakeOrange)
        .onChange(of: deepLinks.shouldRouteToSignUp) { _, shouldRoute in
            guard shouldRoute else { return }
            path.append(.signUp)
            deepLinks.shouldRouteToSignUp = false
        }
        .task {
            if deepLinks.shouldRouteToSignUp {
                path.append(.signUp)
                deepLinks.shouldRouteToSignUp = false
            }
        }
    }

    private func signInWithGoogle() {
        Task {
            isSigningIn = true
            defer { isSigningIn = false }
            do {
                try await auth.signInWithGoogle()
                // On success, RootView swaps to MainView via the published session.
            } catch let error as GIDSignInError where error.code == .canceled {
                // User dismissed the Google sheet — not an error worth surfacing.
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
