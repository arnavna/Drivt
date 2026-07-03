import SwiftUI

/// Profile strip at the top of Garage: avatar (Google photo, falls back to
/// initials), name, join date, and a logout affordance. Sourced from the
/// signed-in Supabase profile — no mock data here.
struct GarageProfileHeader: View {
    let profile: Profile?
    let email: String?
    let onLogout: () -> Void

    private var displayName: String {
        profile?.displayName ?? profile?.username ?? email ?? "You"
    }

    private var initials: String {
        let letters = displayName
            .split(separator: " ")
            .prefix(2)
            .compactMap { $0.first }
        return letters.isEmpty ? "?" : String(letters).uppercased()
    }

    private var joinedLabel: String {
        guard let createdAt = profile?.createdAt else { return "" }
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM yyyy"
        return "joined \(formatter.string(from: createdAt))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                avatar

                VStack(alignment: .leading, spacing: 3) {
                    Text(displayName)
                        .font(.headline)
                        .foregroundColor(GAC.textMain)
                    if let username = profile?.username {
                        Text("@\(username)\(joinedLabel.isEmpty ? "" : " · \(joinedLabel)")")
                            .font(.caption)
                            .foregroundColor(GAC.textFaint)
                    } else if !joinedLabel.isEmpty {
                        Text(joinedLabel)
                            .font(.caption)
                            .foregroundColor(GAC.textFaint)
                    }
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

            Button(action: onLogout) {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.left.square")
                    Text("Log out")
                }
                .font(.caption.weight(.medium))
                .foregroundColor(GAC.textMuted)
            }
        }
    }

    @ViewBuilder
    private var avatar: some View {
        if let urlString = profile?.avatarURL, let url = URL(string: urlString) {
            AsyncImage(url: url) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFill()
                } else {
                    initialsAvatar
                }
            }
            .frame(width: 52, height: 52)
            .clipShape(Circle())
            .overlay(Circle().stroke(GAC.border, lineWidth: 1))
        } else {
            initialsAvatar
        }
    }

    private var initialsAvatar: some View {
        Circle()
            .fill(GAC.raised)
            .frame(width: 52, height: 52)
            .overlay(
                Text(initials)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(GAC.textMain)
            )
            .overlay(Circle().stroke(GAC.border, lineWidth: 1))
    }
}

#Preview {
    GarageProfileHeader(profile: nil, email: "sujan@example.com", onLogout: {})
        .padding(16)
        .background(GAC.bg)
}
