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
                Spacer()

                header

                Spacer()

                FeatureShowcase()
                    .aspectRatio(1, contentMode: .fit)

                Spacer()
                    .frame(height: 24)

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
/// the CTAs. Purely presentational — no state feeds back into auth.
private struct FeatureShowcase: View {
    private struct Feature: Identifiable {
        let id = UUID()
        let symbol: String
        let title: String
        let description: String
    }

    private let features: [Feature] = [
        Feature(
            symbol: "camera.fill",
            title: "Spot Rare Cars",
            description: "Track everything from common to exotic vehicles"
        ),
        Feature(
            symbol: "car.side.fill",
            title: "Build Your Garage",
            description: "Show off the your dream and owned cars"
        ),
        Feature(
            symbol: "trophy.fill",
            title: "Beat Your Friends",
            description: "Play car spotting games and top the leaderboards"
        )
    ]

    @State private var selection = 0

    private let autoRotateTimer = Timer.publish(every: 5, on: .main, in: .common).autoconnect()

    var body: some View {
        TabView(selection: $selection) {
            ForEach(Array(features.enumerated()), id: \.element.id) { index, feature in
                FeatureCard(feature: feature)
                    .padding(.horizontal, 4)
                    .tag(index)
            }
        }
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

    private struct FeatureCard: View {
        let feature: Feature

        var body: some View {
            VStack(spacing: 20) {
                Image(systemName: feature.symbol)
                    .font(.system(size: 60, weight: .semibold))
                    .foregroundColor(AppColor.brakeOrange)
                    .shadow(color: AppColor.brakeOrange.opacity(0.15), radius: 8, x: 0, y: 4)

                Text(feature.title)
                    .font(.system(.title2, design: .rounded).weight(.heavy))
                    .foregroundColor(AppColor.brakeOrange)
                    .shadow(color: AppColor.brakeOrange.opacity(0.15), radius: 8, x: 0, y: 4)

                Text(feature.description)
                    .font(.body)
                    .foregroundColor(.white)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.bottom, 24)
        }
    }
}
