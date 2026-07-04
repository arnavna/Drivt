import SwiftUI
import UIKit

/// Shared Night Drive styling for the email/password fields across the auth screens.
struct AuthTextField: View {
    let placeholder: String
    @Binding var text: String
    var isSecure: Bool = false
    var keyboardType: UIKeyboardType = .default
    var textContentType: UITextContentType?

    var body: some View {
        SwiftUI.Group {
            if isSecure {
                SecureField("", text: $text, prompt: placeholderText)
            } else {
                TextField("", text: $text, prompt: placeholderText)
                    .keyboardType(keyboardType)
                    .autocapitalization(.none)
                    .autocorrectionDisabled()
            }
        }
        .textContentType(textContentType)
        .foregroundColor(AppColor.textMain)
        .padding(.horizontal, 16)
        .frame(height: 48)
        .background(AppColor.surface)
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(AppColor.border, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private var placeholderText: Text {
        Text(placeholder).foregroundColor(AppColor.textFaint)
    }
}
