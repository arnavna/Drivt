import SwiftUI
import Auth

/// App root. Branches on the auth session: RootTabView when signed in, LoginView when not.
///
/// AuthService restores any persisted session on launch (via its authStateChanges
/// listener), so a returning user lands straight on the tabs and skips login.
/// Signed-in users with a null `profiles.username` — first run, or a signup that
/// never finished onboarding — are routed into OnboardingView instead of the tabs.
struct RootView: View {
    @StateObject private var auth = AuthService()
    @State private var profile: Profile?

    private let userService = UserService()

    var body: some View {
        Group {
            // `isRecoveringPassword` means verifyOTP already established a real
            // session for a forgot-password code — keep the auth flow (LoginView's
            // NavigationStack, mid password reset) on screen instead of jumping
            // into onboarding/tabs before the new password is actually saved.
            if auth.session == nil || auth.isRecoveringPassword {
                LoginView()
            } else if let profile {
                if profile.username == nil {
                    OnboardingView(profile: profile) { updated in
                        self.profile = updated
                    }
                } else {
                    RootTabView()
                }
            } else {
                // Session exists but the profile hasn't loaded yet — avoids a
                // flash of the main tabs before we know if onboarding is needed.
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(AppColor.background.ignoresSafeArea())
            }
        }
        .environmentObject(auth)
        .task(id: auth.session?.user.id) {
            guard auth.session != nil else {
                profile = nil
                return
            }
            profile = try? await userService.fetchProfile()
        }
    }
}
