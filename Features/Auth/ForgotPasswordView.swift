import SwiftUI

/// Password reset via emailed link: request a link, then wait for the user to
/// tap it — the app's `.onOpenURL` (AuthService.handlePasswordRecoveryLink)
/// catches the redirect and RootView swaps to ResetPasswordView from there.
/// Presented as a sheet from SignInView, sharing its email field via binding.
struct ForgotPasswordView: View {
    @Binding var email: String

    @EnvironmentObject private var auth: AuthService
    @Environment(\.dismiss) private var dismiss

    @State private var isSubmitting = false
    @State private var errorMessage: String?
    @State private var showConfirmation = false

    // Cooldown itself lives on `auth` (see AuthService.passwordResetCooldownUntil)
    // so it survives this view being dismissed and recreated; `now` just drives
    // the countdown redraw while a cooldown is in progress.
    @State private var now = Date()
    @State private var tickTask: Task<Void, Never>?

    @FocusState private var emailFieldFocused: Bool

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                    .onTapGesture { emailFieldFocused = false }

                VStack(spacing: 32) {
                    heroIcon

                    header

                    emailField

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundColor(AppColor.brakeOrange)
                    }

                    sendButton

                    Spacer()
                }
                .padding(.horizontal, 24)
                .padding(.top, 48)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        withAnimation {
                            dismiss()
                        }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.body.weight(.semibold))
                            .foregroundColor(.white)
                    }
                }
            }
        }
        .onAppear {
            if normalizedEmail.isEmpty {
                emailFieldFocused = true
            }
            if cooldownRemaining > 0 { startTicking() }
        }
        .onDisappear { tickTask?.cancel() }
        .alert(
            "Check Your Inbox",
            isPresented: $showConfirmation
        ) {
            Button("OK", role: .cancel) {
                withAnimation {
                    dismiss()
                }
            }
        } message: {
            Text("We've sent a reset password link to \(normalizedEmail). Check your inbox.")
        }
        .alert(
            "Something went wrong",
            isPresented: Binding(
                get: { errorMessage != nil && !isSubmitting },
                set: { if !$0 { errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var heroIcon: some View {
        Image(systemName: "lock.shield.fill")
            .font(.system(size: 80))
            .foregroundColor(AppColor.brakeOrange)
            .shadow(color: AppColor.brakeOrange.opacity(0.2), radius: 10, x: 0, y: 5)
            .padding(.vertical, 8)
    }

    private var header: some View {
        VStack(spacing: 8) {
            Text("Forgot your password? No worries.")
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .foregroundColor(.white)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Text("Just enter your email so we can send you a reset password link.")
                .font(.subheadline)
                .foregroundColor(.white.opacity(0.6))
                .multilineTextAlignment(.center)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
    }

    private var emailField: some View {
        VStack(spacing: 8) {
            TextField(
                "",
                text: $email,
                prompt: Text("Email Address").foregroundColor(.white.opacity(0.35))
            )
            .keyboardType(.emailAddress)
            .textContentType(.username)
            .autocapitalization(.none)
            .autocorrectionDisabled()
            .focused($emailFieldFocused)
            .foregroundColor(.white)
            .padding(.vertical, 10)
            .background(Color.clear)
            .onChange(of: email) { _, _ in
                if errorMessage != nil { errorMessage = nil }
            }

            Rectangle()
                .fill(emailFieldFocused ? AppColor.brakeOrange : Color.white.opacity(0.25))
                .frame(height: 1.5)
                .shadow(
                    color: emailFieldFocused ? AppColor.brakeOrange.opacity(0.6) : .clear,
                    radius: 6
                )
        }
        .animation(.easeInOut(duration: 0.2), value: emailFieldFocused)
    }

    private var sendButton: some View {
        Button(action: sendLink) {
            SwiftUI.Group {
                if isSubmitting {
                    ProgressView().tint(.white)
                } else if !canResend {
                    Text("Resend Link (\(cooldownRemaining)s)")
                        .font(.body.weight(.bold))
                        .foregroundColor(.white)
                } else {
                    Text("Send Link")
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

    private var normalizedEmail: String {
        email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var cooldownRemaining: Int {
        guard let until = auth.passwordResetCooldownUntil else { return 0 }
        return max(0, Int(until.timeIntervalSince(now).rounded(.up)))
    }

    private var canResend: Bool { cooldownRemaining == 0 }

    private var canSubmit: Bool {
        canResend && !isSubmitting && isValidEmail(normalizedEmail)
    }

    private func isValidEmail(_ email: String) -> Bool {
        let pattern = #"^\S+@\S+\.\S+$"#
        return email.range(of: pattern, options: .regularExpression) != nil
    }

    private func sendLink() {
        guard canSubmit else { return }
        Task {
            isSubmitting = true
            defer { isSubmitting = false }
            do {
                try await auth.requestPasswordReset(email: normalizedEmail)
                showConfirmation = true
                startTicking()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func startTicking() {
        tickTask?.cancel()
        now = Date()
        tickTask = Task {
            while cooldownRemaining > 0 {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                now = Date()
            }
        }
    }
}
