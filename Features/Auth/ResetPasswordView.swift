import SwiftUI

/// Presented by RootView as a full-screen cover once a password-recovery deep
/// link has been detected (AuthService.isRecoveringPassword, set by
/// handlePasswordRecoveryLink — see RootView for why presentation is decoupled
/// from that flag rather than a direct branch on it). All that's left here is
/// to actually save a new password. Pure black, high-contrast restyle to match
/// the rest of the auth flow.
///
/// Presented outside any NavigationStack (same situation as OnboardingView),
/// so it gets no native back-swipe/toolbar — the chevron overlay below is
/// copied from OnboardingView's identical fix. Unlike OnboardingView, there's
/// deliberately no edge-swipe gesture here: an accidental swipe mid-recovery
/// would kill the active session, so exiting requires the explicit chevron tap.
struct ResetPasswordView: View {
    @EnvironmentObject private var auth: AuthService
    @Environment(\.dismiss) private var dismiss

    @State private var password = ""
    @State private var confirmPassword = ""
    @State private var isPasswordVisible = false
    @State private var isConfirmPasswordVisible = false
    @State private var isSubmitting = false
    @State private var errorMessage: String?
    @State private var didSucceed = false

    @State private var isVerifyingSession = true
    @State private var showExpiredAlert = false

    @FocusState private var focusedField: Field?

    private enum Field {
        case password, confirmPassword
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()
                .onTapGesture { focusedField = nil }

            VStack(spacing: 32) {
                header

                VStack(spacing: 24) {
                    passwordField
                    confirmPasswordField
                }

                requirementsChecklist

                if let errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundColor(AppColor.brakeOrange)
                }

                updateButton

                Spacer()
            }
            .padding(.horizontal, 24)
            .padding(.top, 48)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .disabled(isVerifyingSession || showExpiredAlert)
            .opacity(isVerifyingSession ? 0.5 : 1)

            backButton
                .padding(.top, 8)
                .padding(.leading, 18)
        }
        .task {
            let isValid = await auth.verifyRecoverySessionValid()
            isVerifyingSession = false
            if !isValid { showExpiredAlert = true }
        }
        .alert(
            "Couldn't update password",
            isPresented: Binding(
                get: { errorMessage != nil && !isSubmitting },
                set: { if !$0 { errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .alert("Password updated", isPresented: $didSucceed) {
            Button("Continue") { dismiss() }
        } message: {
            Text("Your password has been updated. You're signed in.")
        }
        .alert("Link Expired", isPresented: $showExpiredAlert) {
            Button("OK") { handleBack() }
        } message: {
            Text("This password reset link has expired. Please request a new one.")
        }
    }

    /// Backs out of the recovery flow without completing a password update.
    /// Signs out first (see AuthService.cancelPasswordRecovery) so the still-live
    /// recovery session can't be used as a signed-in backdoor with the old
    /// password left unchanged, then dismisses back to WelcomeView.
    private func handleBack() {
        Task {
            await auth.cancelPasswordRecovery()
            withAnimation {
                dismiss()
            }
        }
    }

    private var backButton: some View {
        Button(action: handleBack) {
            Image(systemName: "chevron.left")
                .font(.body.weight(.semibold))
                .foregroundColor(.white)
                .padding(.leading, 6)
                .contentShape(Rectangle())
                .padding(.vertical, 8)
                .padding(.trailing, 12)
        }
    }

    private var header: some View {
        VStack(spacing: 8) {
            Text("Let's reset your password")
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .foregroundColor(.white)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Text("Choose a new password for your account")
                .font(.subheadline)
                .foregroundColor(.white.opacity(0.6))
                .multilineTextAlignment(.center)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
    }

    private var passwordField: some View {
        VStack(spacing: 8) {
            HStack {
                if isPasswordVisible {
                    TextField("", text: $password, prompt: Text("New password").foregroundColor(.white.opacity(0.35)))
                        .textContentType(.newPassword)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .focused($focusedField, equals: .password)
                        .foregroundColor(.white)
                } else {
                    SecureField("", text: $password, prompt: Text("New password").foregroundColor(.white.opacity(0.35)))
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
                    TextField("", text: $confirmPassword, prompt: Text("Confirm password").foregroundColor(.white.opacity(0.35)))
                        .textContentType(.newPassword)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .focused($focusedField, equals: .confirmPassword)
                        .foregroundColor(.white)
                } else {
                    SecureField("", text: $confirmPassword, prompt: Text("Confirm password").foregroundColor(.white.opacity(0.35)))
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

    private var requirementsChecklist: some View {
        VStack(alignment: .leading, spacing: 8) {
            requirementRow("At least 8 characters", isMet: password.count >= 8)
            requirementRow("Passwords match", isMet: !password.isEmpty && password == confirmPassword)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func requirementRow(_ text: String, isMet: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: isMet ? "checkmark.circle.fill" : "circle")
                .foregroundColor(isMet ? AppColor.brakeOrange : .white.opacity(0.3))
            Text(text)
                .font(.footnote)
                .foregroundColor(isMet ? .white.opacity(0.8) : .white.opacity(0.4))
        }
        .animation(.easeInOut(duration: 0.15), value: isMet)
    }

    private var updateButton: some View {
        Button(action: updatePassword) {
            SwiftUI.Group {
                if isSubmitting {
                    ProgressView().tint(.white)
                } else {
                    Text("Update Password")
                        .font(.body.weight(.bold))
                        .foregroundColor(.white)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: 52)
            .background(AppColor.brakeOrange)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .contentShape(Rectangle())
        }
        .disabled(!canSubmit || isSubmitting)
        .opacity(canSubmit ? 1 : 0.5)
    }

    private var canSubmit: Bool {
        password.count >= 8 && password == confirmPassword
    }

    private func updatePassword() {
        Task {
            isSubmitting = true
            defer { isSubmitting = false }
            do {
                guard password == confirmPassword else {
                    errorMessage = "Passwords don't match."
                    return
                }
                try await auth.updatePassword(password)
                // The session from the recovery link is still valid, so
                // dismissing this cover reveals onboarding/tabs underneath
                // rather than forcing a fresh sign-in.
                didSucceed = true
            } catch AppAuthError.sessionExpired {
                showExpiredAlert = true
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
