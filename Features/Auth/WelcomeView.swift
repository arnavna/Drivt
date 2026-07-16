import SwiftUI
import UIKit
import Combine

/// Signed-out landing screen: Create Account and Sign In, each a clearly
/// separate path (no shared "smart email" funnel). Google sign-in lives on
/// the individual Sign Up / Sign In screens, not here.
/// Night Drive themed. Hosts the auth flow's single NavigationStack.
struct WelcomeView: View {
    @EnvironmentObject private var deepLinks: DeepLinkRouter

    @State private var path: [AuthRoute] = []

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                // 1. Logo + app subheader — untouched.
                Spacer()
                    .frame(height: 40)

                header

                // 2–3. Clean, positive gap before the tab header + card
                // carousel (now a fixed, deterministic height — see
                // FeatureShowcase.carouselHeight — so this gap can never be
                // eaten into by the carousel overflowing its box).
                Spacer()
                    .frame(height: 32)

                FeatureShowcase()

                // 4–5. Page dots live inside FeatureShowcase's own frame;
                // this flexible spacer just gives the button area room to
                // breathe, using the free space lower on the screen instead
                // of cramming everything toward the top.
                Spacer(minLength: 24)

                actions
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppColor.background.ignoresSafeArea())
            .navigationDestination(for: AuthRoute.self) { route in
                switch route {
                case .signUp:
                    SignUpView(path: $path)
                case .signIn:
                    SignInView(path: $path)
                case .verifyEmail(let email):
                    EmailVerificationView(email: email, path: $path)
                case .forgotPassword(let email):
                    ForgotPasswordView(email: email)
                case .createPassword(let email):
                    CreatePasswordView(email: email, path: $path)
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

    private var header: some View {
        VStack(spacing: 16) {
            Image("drivt-logo-transparent")
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(height: 92)
                .foregroundColor(AppColor.brakeOrange)

            Text("Spot rare cars. Build your garage.")
                .font(.title3)
                .fontWeight(.bold)
                .foregroundColor(AppColor.textMain)
                .multilineTextAlignment(.center)
        }
    }

    private var actions: some View {
        VStack(spacing: 14) {
            Button {
                path.append(.signUp)
            } label: {
                Text("Get Started")
                    .font(.body)
                    .fontWeight(.bold)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(AppColor.brakeOrange)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
            }

            Button {
                path.append(.signIn)
            } label: {
                Text("Already have an account? ")
                    .foregroundColor(AppColor.textMain.opacity(0.6))
                + Text("Log In")
                    .foregroundColor(AppColor.textMain.opacity(0.85))
                    .fontWeight(.semibold)
            }
            .font(.subheadline)
            .padding(.top, 2)
        }
        .padding(.bottom, 40)
    }
}

/// Swipeable "what you can do here" preview shown between the header and
/// the CTAs. Purely presentational — no state feeds back into auth. Each
/// page pairs an orange tab header + description with a "Real UI" preview
/// card built from the app's actual feed/garage/games components (see
/// `OnboardingPreviewCards.swift`) rather than a generic icon, so what a
/// signed-out user sees here matches what the product actually looks like.
private struct FeatureShowcase: View {
    private struct Feature: Identifiable {
        let id = UUID()
        let title: String
        let description: String
    }

    private let features: [Feature] = [
        Feature(
            title: "Spot Rare Cars",
            description: "Track everything from common to exotic vehicles"
        ),
        Feature(
            title: "Build Your Garage",
            description: "Show off your dream and owned cars"
        ),
        Feature(
            title: "Beat Your Friends",
            description: "Play car spotting games and top the leaderboards"
        )
    ]

    @State private var selection = 0

    private let autoRotateTimer = Timer.publish(every: 5, on: .main, in: .common).autoconnect()

    /// Tall enough to hold every preview card at its natural height —
    /// `DreamCarSection`'s hero (the tallest of the three) lands around
    /// 280–290pt, `OnboardingLeaderboardCard`'s `ActiveGameView`-styled rows
    /// around 260pt — without clipping into real content. A few points of
    /// headroom above the tallest estimate since these are arithmetic
    /// estimates, not a measured layout pass. Keeps the carousel's overall
    /// size perfectly stable across all three tabs instead of resizing per
    /// page.
    private let cardHeight: CGFloat = 310

    /// Explicit total height for the whole `TabView` page (title +
    /// description + `cardHeight` + the paddings between them, see
    /// `FeatureCard.body`). `TabView` with `.page` style has no reliable
    /// intrinsic content size — left unconstrained inside a `VStack`
    /// between `Spacer`s, it can under-report its true height, so a page's
    /// actual (taller) content paints outside its reserved layout box
    /// rather than being contained by it. That's what was overlapping
    /// `WelcomeView.header` above it, regardless of how much spacing sat
    /// between them — the box itself was under-sized, not just
    /// mispositioned. An explicit frame here removes that ambiguity.
    private let carouselHeight: CGFloat = 470

    var body: some View {
        TabView(selection: $selection) {
            FeatureCard(feature: features[0], cardHeight: cardHeight) {
                OnboardingSpotCard()
            }
            .padding(.horizontal, 4)
            .tag(0)

            FeatureCard(feature: features[1], cardHeight: cardHeight) {
                OnboardingGarageCard()
            }
            .padding(.horizontal, 4)
            .tag(1)

            FeatureCard(feature: features[2], cardHeight: cardHeight) {
                OnboardingLeaderboardCard()
            }
            .padding(.horizontal, 4)
            .tag(2)
        }
        .frame(height: carouselHeight)
        .tabViewStyle(.page(indexDisplayMode: .always))
        .indexViewStyle(.page(backgroundDisplayMode: .never))
        .onAppear {
            UIPageControl.appearance().currentPageIndicatorTintColor = UIColor(AppColor.brakeOrange)
            UIPageControl.appearance().pageIndicatorTintColor = UIColor.white.withAlphaComponent(0.25)
        }
        .onReceive(autoRotateTimer) { _ in
            withAnimation(.easeInOut) {
                selection = (selection + 1) % features.count
            }
        }
    }

    private struct FeatureCard<Content: View>: View {
        let feature: Feature
        let cardHeight: CGFloat
        let content: Content

        init(feature: Feature, cardHeight: CGFloat, @ViewBuilder content: () -> Content) {
            self.feature = feature
            self.cardHeight = cardHeight
            self.content = content()
        }

        var body: some View {
            VStack(spacing: 10) {
                Text(feature.title)
                    .font(.system(.title2, design: .rounded).weight(.heavy))
                    .foregroundColor(AppColor.brakeOrange)
                    .shadow(color: AppColor.brakeOrange.opacity(0.45), radius: 14, x: 0, y: 6)

                // Matches WelcomeView.header's own subheader exactly
                // (font/weight/color/alignment) — same typographic voice
                // top-to-bottom on this screen instead of two different
                // "secondary text" treatments.
                Text(feature.description)
                    .font(.title3)
                    .fontWeight(.bold)
                    .foregroundColor(AppColor.textMain)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16)

                content
                    .padding(.top, 18)
                    .frame(height: cardHeight, alignment: .top)
                    .clipped()
            }
            .padding(.bottom, 30)
        }
    }
}
