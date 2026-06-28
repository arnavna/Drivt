import SwiftUI

struct GarageProfileHeader: View {
    let user: GarageUser

    var body: some View {
        HStack(spacing: 14) {
            // Avatar
            Circle()
                .fill(GAC.raised)
                .frame(width: 52, height: 52)
                .overlay(
                    Text(user.initials)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(GAC.textMain)
                )
                .overlay(Circle().stroke(GAC.border, lineWidth: 1))

            VStack(alignment: .leading, spacing: 3) {
                Text(user.name)
                    .font(.headline)
                    .foregroundColor(GAC.textMain)
                Text("\(user.handle) · \(user.joinedLabel)")
                    .font(.caption)
                    .foregroundColor(GAC.textFaint)
            }

            Spacer()

            Button {
                // edit flow not implemented
            } label: {
                Text("Edit")
                    .font(.caption.weight(.medium))
                    .foregroundColor(GAC.textMuted)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(GAC.raised)
                    .cornerRadius(6)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(GAC.border, lineWidth: 1))
            }
        }
    }
}

#Preview {
    GarageProfileHeader(user: GarageMockData.user)
        .padding(16)
        .background(GAC.bg)
}
