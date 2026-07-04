import SwiftUI
import GoogleSignIn
import GoogleSignInSwift

/// Signed-out screen: app name + Sign in with Google. Night Drive themed.
struct LoginView: View {
    @EnvironmentObject private var auth: AuthService

    @State private var isSigningIn = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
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

                Group {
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
                                action: signIn
                            )
                            .frame(height: 48)

                            HStack {
                                Rectangle().fill(AppColor.border).frame(height: 1)
                                Text("or")
                                    .font(.footnote)
                                    .foregroundColor(AppColor.textFaint)
                                Rectangle().fill(AppColor.border).frame(height: 1)
                            }

                            NavigationLink("Continue with email") {
                                EmailEntryView()
                            }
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
        }
        .tint(AppColor.brakeOrange)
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
