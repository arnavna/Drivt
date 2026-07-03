import SwiftUI

struct SpotSubmitButton: View {
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("Post spot")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(AppColor.background)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(isEnabled ? AppColor.brakeOrange : AppColor.brakeOrange.opacity(0.4))
                .cornerRadius(12)
        }
        .disabled(!isEnabled)
    }
}

#Preview {
    VStack(spacing: 12) {
        SpotSubmitButton(isEnabled: true, action: {})
        SpotSubmitButton(isEnabled: false, action: {})
    }
    .padding(16)
    .background(AppColor.background)
}
