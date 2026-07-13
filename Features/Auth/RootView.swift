import SwiftUI
import Auth

/// App root. Branches on the auth session: RootTabView when signed in, WelcomeView when not.
///
/// AuthService restores any persisted session on launch (via its authStateChanges
/// listener), so a returning user lands straight on the tabs and skips login.
/// Signed-in users with a null `profiles.username` — first run, or a signup that
/// never finished onboarding — are routed into OnboardingView instead of the tabs.
struct RootView: View {
    @ObservedObject var auth: AuthService
    @EnvironmentObject private var deepLinks: DeepLinkRouter
    @State private var profile: Profile?

    // Presentation for ResetPasswordView is its own state rather than a
    // direct branch on `auth.isRecoveringPassword`. `handlePasswordRecoveryLink`
    // flips that flag on *before* the deep link's code is exchanged for a
    // session, and a plain `if auth.session == nil { WelcomeView() }` above a
    // `isRecoveringPassword` branch would keep showing WelcomeView during that
    // gap (or forever, if the exchange fails) since it's checked first. A
    // `fullScreenCover` bound to this instead presents immediately over
    // whatever's already on screen, independent of `session`, and only reacts
    // to the flag turning *on* — ResetPasswordView dismisses itself once the
    // user acknowledges success, rather than being yanked away the instant
    // `updatePassword` clears the flag internally.
    @State private var showResetPassword = false

    private let userService = UserService()

    var body: some View {
        SwiftUI.Group {
            if auth.session == nil {
                WelcomeView()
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
        .fullScreenCover(isPresented: $showResetPassword) {
            ResetPasswordView()
                .environmentObject(auth)
        }
        .sheet(item: $deepLinks.profileIDToShow) { userID in
            ProfilePreviewView(userID: userID)
        }
        .onChange(of: auth.isRecoveringPassword) { _, isRecovering in
            if isRecovering {
                showResetPassword = true
            }
        }
        .task(id: auth.session?.user.id) {
            guard auth.session != nil else {
                profile = nil
                return
            }
            do {
                profile = try await userService.fetchProfile()
            } catch {
                profile = nil
                if AuthService.isSessionInvalidatedError(error) {
                    // The account behind this session was deleted server-side
                    // (no `profiles` row left to fetch) — clear the dead
                    // session so this doesn't just spin on ProgressView
                    // forever. Falls back to WelcomeView once `session` is nil.
                    try? await auth.signOut()
                }
                return
            }

            // A /profile/* link opened while logged out routed here via
            // WelcomeView -> sign-up/sign-in; now that a session exists
            // (either flow lands here — this task keys on session, not a
            // specific auth path), show the profile that was waiting on it.
            if let targetID = ReferralService.pendingProfileTargetID {
                ReferralService.clearPendingProfileTarget()
                deepLinks.profileIDToShow = targetID
            }
        }
    }
}
