import SwiftUI

/// Create-account flow, Step 2: Password creation. Pushed from SignUpView
/// once the email is validated. On success, pushes EmailVerificationView to
/// complete signup via OTP. Pure black, high-contrast restyle to match Step 1.
struct CreatePasswordView: View {
    let email: String
    @Binding var path: [AuthRoute]

    @EnvironmentObject private var auth: AuthService

    @State private var password = ""
    @State private var confirmPassword = ""
    @State private var isPasswordVisible = false
    @State private var isConfirmPasswordVisible = false
    @State private var isSubmitting = false
    @State private var errorMessage: String?
    @State private var showEmailInUseAlert = false

    @FocusState private var focusedField: Field?

    private enum Field {
        case password, confirmPassword
    }

    var body: some View {
        VStack(spacing: 32) {
            header

            VStack(spacing: 24) {
                passwordField
                confirmPasswordField
            }

            continueButton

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
            Text("Sweet, let's\ncreate a password.")
                .font(.system(size: 32, weight: .black, design: .rounded))
                .foregroundColor(.white)
                .fixedSize(horizontal: false, vertical: true)

            Text("Must be at least 8 characters.")
                .font(.title3.weight(.medium))
                .foregroundColor(.white.opacity(0.6))
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var passwordField: some View {
        VStack(spacing: 8) {
            HStack {
                if isPasswordVisible {
                    TextField("Password", text: $password)
                        .textContentType(.newPassword)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .focused($focusedField, equals: .password)
                        .foregroundColor(.white)
                } else {
                    SecureField("Password", text: $password)
                        .textContentType(.newPassword)
                        .focused($focusedField, equals: .password)
                        .foregroundColor(.white)
                }

                Button {
                    isPasswordVisible.toggle()
                } label: {
                    Image(systemName: isPasswordVisible ? "eye.slash" : "eye")
                        .foregroundColor(.white.opacity(0.5))
                }
            }
            .padding(.vertical, 10)
            .background(Color.clear)

            Rectangle()
                .fill(focusedField == .password ? AppColor.brakeOrange : Color.white.opacity(0.25))
                .frame(height: 1.5)
                .shadow(
                    color: focusedField == .password ? AppColor.brakeOrange.opacity(0.6) : .clear,
                    radius: 6
                )
        }
        .animation(.easeInOut(duration: 0.2), value: focusedField)
    }

    private var confirmPasswordField: some View {
        VStack(spacing: 8) {
            HStack {
                if isConfirmPasswordVisible {
                    TextField("Confirm Password", text: $confirmPassword)
                        .textContentType(.newPassword)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .focused($focusedField, equals: .confirmPassword)
                        .foregroundColor(.white)
                } else {
                    SecureField("Confirm Password", text: $confirmPassword)
                        .textContentType(.newPassword)
                        .focused($focusedField, equals: .confirmPassword)
                        .foregroundColor(.white)
                }

                Button {
                    isConfirmPasswordVisible.toggle()
                } label: {
                    Image(systemName: isConfirmPasswordVisible ? "eye.slash" : "eye")
                        .foregroundColor(.white.opacity(0.5))
                }
            }
            .padding(.vertical, 10)
            .background(Color.clear)

            Rectangle()
                .fill(focusedField == .confirmPassword ? AppColor.brakeOrange : Color.white.opacity(0.25))
                .frame(height: 1.5)
                .shadow(
                    color: focusedField == .confirmPassword ? AppColor.brakeOrange.opacity(0.6) : .clear,
                    radius: 6
                )
        }
        .animation(.easeInOut(duration: 0.2), value: focusedField)
    }

    private var continueButton: some View {
        Button(action: continueTapped) {
            if isSubmitting {
                ProgressView()
                    .tint(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(AppColor.brakeOrange.opacity(canContinue ? 1 : 0.4))
                    .cornerRadius(14)
                    .contentShape(RoundedRectangle(cornerRadius: 14))
            } else {
                Text("Continue")
                    .font(.body.weight(.bold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(AppColor.brakeOrange.opacity(canContinue ? 1 : 0.4))
                    .cornerRadius(14)
                    .contentShape(RoundedRectangle(cornerRadius: 14))
            }
        }
        .disabled(!canContinue || isSubmitting)
    }

    private var canContinue: Bool {
        password.count >= 8 && password == confirmPassword
    }

    private func continueTapped() {
        Task {
            isSubmitting = true
            defer { isSubmitting = false }
            do {
                let outcome = try await auth.signUp(email: email, password: password)
                switch outcome {
                case .confirmationRequired:
                    path.append(.verifyEmail(email))
                case .signedIn:
                    break // RootView routes away once `session` publishes.
                case .emailInUse:
                    showEmailInUseAlert = true
                }
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

#Preview {
    NavigationStack {
        CreatePasswordView(email: "test@example.com", path: .constant([]))
            .environmentObject(AuthService())
    }
    .preferredColorScheme(.dark)
}
