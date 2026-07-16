import SwiftUI

/// Create-account flow, Step 2: Password creation. Pushed from SignUpView
/// once the email is validated. On success, pushes EmailVerificationView to
/// complete signup via OTP. Pure black, high-contrast restyle to match Step 1.
struct CreatePasswordView: View {
    let email: String
    @Binding var path: [AuthRoute]

    @State private var password = ""
    @State private var confirmPassword = ""
    @State private var isPasswordVisible = false
    @State private var isConfirmPasswordVisible = false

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
        secureField(
            placeholder: "Password",
            text: $password,
            isVisible: $isPasswordVisible,
            contentType: .newPassword,
            field: .password
        )
    }

    private var confirmPasswordField: some View {
        secureField(
            placeholder: "Confirm Password",
            text: $confirmPassword,
            isVisible: $isConfirmPasswordVisible,
            contentType: .password,
            field: .confirmPassword
        )
    }

    private func secureField(
        placeholder: String,
        text: Binding<String>,
        isVisible: Binding<Bool>,
        contentType: UITextContentType,
        field: Field
    ) -> some View {
        let isFocused = focusedField == field

        return VStack(spacing: 8) {
            HStack {
                if isVisible.wrappedValue {
                    TextField(
                        "",
                        text: text,
                        prompt: Text(placeholder).foregroundColor(.white.opacity(0.35))
                    )
                    .textContentType(contentType)
                    .autocapitalization(.none)
                    .autocorrectionDisabled()
                    .focused($focusedField, equals: field)
                    .foregroundColor(.white)
                } else {
                    SecureField(
                        "",
                        text: text,
                        prompt: Text(placeholder).foregroundColor(.white.opacity(0.35))
                    )
                    .textContentType(contentType)
                    .autocapitalization(.none)
                    .autocorrectionDisabled()
                    .focused($focusedField, equals: field)
                    .foregroundColor(.white)
                }

                Button {
                    isVisible.wrappedValue.toggle()
                } label: {
                    Image(systemName: isVisible.wrappedValue ? "eye.slash" : "eye")
                        .foregroundColor(.white.opacity(0.5))
                }
            }
            .padding(.vertical, 10)
            .background(Color.clear)

            Rectangle()
                .fill(isFocused ? AppColor.brakeOrange : Color.white.opacity(0.25))
                .frame(height: 1.5)
                .shadow(
                    color: isFocused ? AppColor.brakeOrange.opacity(0.6) : .clear,
                    radius: 6
                )
        }
        .animation(.easeInOut(duration: 0.2), value: isFocused)
    }

    private var continueButton: some View {
        Button(action: continueTapped) {
            Text("Continue")
                .font(.body.weight(.bold))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(AppColor.brakeOrange.opacity(canContinue ? 1 : 0.4))
                .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .disabled(!canContinue)
    }

    private var canContinue: Bool {
        password.count >= 8 && password == confirmPassword
    }

    private func continueTapped() {
        path.append(.verifyEmail(email))
    }
}

#Preview {
    NavigationStack {
        CreatePasswordView(email: "test@example.com", path: .constant([]))
    }
    .preferredColorScheme(.dark)
}
