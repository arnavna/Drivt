import SwiftUI

/// Single email field. Branches to PasswordView (existing account) or
/// SignUpView (new account) via the `email_exists` RPC. Night Drive themed,
/// pushed from LoginView.
struct EmailEntryView: View {
    @EnvironmentObject private var auth: AuthService

    @State private var email = ""
    @State private var isChecking = false
    @State private var errorMessage: String?
    @State private var route: Route?

    private enum Route: Hashable {
        case password(String)
        case signUp(String)
    }

    var body: some View {
        VStack(spacing: 24) {
            VStack(spacing: 8) {
                Text("What's your email?")
                    .font(.system(size: 28, weight: .semibold, design: .rounded))
                    .foregroundColor(AppColor.textMain)

                Text("We'll check if you already have an account.")
                    .font(.subheadline)
                    .foregroundColor(AppColor.textMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            AuthTextField(
                placeholder: "Email",
                text: $email,
                keyboardType: .emailAddress,
                textContentType: .username
            )

            Button(action: checkEmail) {
                if isChecking {
                    ProgressView().tint(AppColor.textMain)
                } else {
                    Text("Continue")
                        .fontWeight(.semibold)
                }
            }
            .frame(height: 48)
            .background(AppColor.brakeOrange)
            .foregroundColor(AppColor.textMain)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .disabled(email.isEmpty || isChecking)
            .opacity(email.isEmpty ? 0.5 : 1)

            Spacer()
        }
        .padding(.horizontal, 24)
        .padding(.top, 32)
        .background(AppColor.background.ignoresSafeArea())
        .navigationDestination(item: $route) { route in
            switch route {
            case .password(let email):
                PasswordView(email: email)
            case .signUp(let email):
                SignUpView(email: email)
            }
        }
        .alert(
            "Couldn't check that email",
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

    private func checkEmail() {
        let normalized = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        Task {
            isChecking = true
            defer { isChecking = false }
            do {
                let exists = try await auth.emailExists(normalized)
                route = exists ? .password(normalized) : .signUp(normalized)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
