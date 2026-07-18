import SwiftUI
import Auth

/// Top-level startup state, resolved from `AuthService`. `.checkingSession`
/// covers the gap between app launch and Supabase finishing its keychain
/// check — treating that gap as "signed out" (rather than "unknown") is what
/// used to cause `WelcomeView` to flash for a second before a restored
/// session came back.
enum AppState: Equatable {
    case checkingSession
    case authenticated
    case unauthenticated
}

/// App root. Branches on the auth session: RootTabView when signed in, WelcomeView when not.
///
/// AuthService restores any persisted session on launch (via its authStateChanges
/// listener), so a returning user lands straight on the tabs and skips login.
/// Signed-in users with a null `profiles.username` — first run, or a signup that
/// never finished onboarding — are routed into OnboardingView instead of the tabs.
struct RootView: View {
    @ObservedObject var auth: AuthService
    @EnvironmentObject private var deepLinks: DeepLinkRouter
    @EnvironmentObject private var router: AppRouter
    @State private var profile: Profile?

    /// Persists across launches. Flipped to `true` once the user taps
    /// "I Agree" on `CommunityRulesView`. Not user-keyed (rules are
    /// app-wide); clear this via `UserDefaults` if rules change and re-
    /// acceptance is required.
    ///
    /// Supabase sync: when `user_settings.has_agreed_to_rules` migration
    /// lands, write to the DB inside `CommunityRulesView.onAgree` before
    /// this flag flips, using `UserSettingsService.syncRulesAgreement()`.
    @AppStorage("hasAgreedToRules") private var hasAgreedToRules = false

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

    /// See `withTimeout` on the `.task(id:)` fetch below — same deadline as
    /// `HomeViewModel.revalidationTimeout`, for the same reason.
    private static let profileFetchTimeout: TimeInterval = 8

    private var appState: AppState {
        guard auth.hasResolvedSession else { return .checkingSession }
        return auth.session == nil ? .unauthenticated : .authenticated
    }

    var body: some View {
        SwiftUI.Group {
            switch appState {
            case .checkingSession:
                // Zero other views render here — no WelcomeView, no
                // RootTabView — so nothing's `.task`/`.onAppear` fires early
                // and the tab bar is genuinely absent, not just covered.
                startupSplash

            case .unauthenticated:
                WelcomeView()
                    .transition(.opacity)

            case .authenticated:
                authenticatedContent
            }
        }
        .animation(.easeOut(duration: 0.25), value: appState)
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
            guard let userID = auth.session?.user.id else {
                profile = nil
                return
            }

            // Cache-first: assign a cached profile immediately, before ever
            // touching the network, so an already-signed-in user with a
            // known identity never sits on the splash screen — not even for
            // `profileFetchTimeout` seconds — while `fetchProfile()` below
            // confirms/refreshes it in the background. Only a genuinely
            // first-ever launch (no session has ever been cached for this
            // user) has nothing to show yet and stays on the splash.
            let cached = await ProfileCache.load(userID: userID)
            if let cached {
                profile = cached
                surfacePendingReferralTarget()
            }

            do {
                // Still timeout-guarded (not to unblock the splash anymore —
                // that already happened above — but so a dead-but-connected
                // link can't leave this background refresh hanging forever).
                let fetched = try await withTimeout(seconds: Self.profileFetchTimeout) { [userService] in
                    try await userService.fetchProfile()
                }
                profile = fetched
                ProfileCache.save(fetched, userID: userID)
                if cached == nil {
                    surfacePendingReferralTarget()
                }
            } catch {
                if AuthService.isSessionInvalidatedError(error) {
                    // The account behind this session was deleted server-side
                    // (no `profiles` row left to fetch) — clear the dead
                    // session even if a cached profile was already showing,
                    // so this doesn't keep presenting a dead identity. Falls
                    // back to WelcomeView once `session` is nil.
                    profile = nil
                    try? await auth.signOut()
                    return
                }
                // Any other failure here is connectivity-shaped (offline, or
                // a `TimeoutError` from a dead-but-connected link). If a
                // cached profile is already showing, there's nothing more to
                // do — it stays as-is. Only a first-ever launch with no
                // connectivity and no prior cache has no identity to route
                // with yet, so the splash stays up until the network returns.
            }
        }
    }

    /// Session resolved to signed-in. Mirrors the pre-`AppState` branching
    /// (profile not yet loaded → splash instead of a flash of the tabs;
    /// `username == nil` → OnboardingView; otherwise RootTabView), except
    /// the final branch now keeps the startup splash layered on top of
    /// `RootTabView` — rather than swapping views — until Home's first load
    /// finishes (`AppRouter.isHomeDataLoaded`, mirrored from
    /// `HomeViewModel.isLoadingData`), so the same splash instance persists
    /// straight through session-check into data-load instead of a second,
    /// separate loading state appearing after it.
    @ViewBuilder
    private var authenticatedContent: some View {
        if let profile {
            if profile.username == nil {
                OnboardingView(profile: profile) { updated in
                    self.profile = updated
                }
            } else if !hasAgreedToRules {
                CommunityRulesView {
                    hasAgreedToRules = true
                }
                .transition(.opacity)
            } else {
                ZStack {
                    RootTabView()
                    if !router.isHomeDataLoaded {
                        startupSplash
                    }
                }
            }
        } else {
            startupSplash
        }
    }

    /// A /profile/* link opened while logged out routed here via
    /// WelcomeView -> sign-up/sign-in; now that a session exists (either
    /// flow lands here — this task keys on session, not a specific auth
    /// path), show the profile that was waiting on it. Called once, from
    /// whichever of cache-load/network-fetch is the first to actually
    /// produce a profile — see the `.task(id:)` above.
    private func surfacePendingReferralTarget() {
        if let targetID = ReferralService.pendingProfileTargetID {
            ReferralService.clearPendingProfileTarget()
            deepLinks.profileIDToShow = targetID
        }
    }

    /// Full-screen black background + the app's mark, tinted the brand
    /// orange. Appears instantly (`.identity` insertion — no fade-in, so
    /// there's never a frame of something else showing through first) and
    /// fades out on removal.
    private var startupSplash: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            Image("drivt-logo-transparent")
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(width: 240, height: 240)
                .foregroundColor(AppColor.brakeOrange)
        }
        .transition(.asymmetric(insertion: .identity, removal: .opacity))
    }
}
