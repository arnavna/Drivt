import SwiftUI
import GoogleSignIn
import GoogleSignInSwift

/// Signed-out screen: app name + Sign in with Google. Night Drive themed.
struct LoginView: View {
    @EnvironmentObject private var auth: AuthService

    @State private var isSigningIn = false
    @State private var errorMessage: String?

    var body: some View {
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
                    GoogleSignInButton(
                        scheme: .dark,
                        style: .wide,
                        action: signIn
                    )
                    .frame(height: 48)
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
    }

    private func signIn() {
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
