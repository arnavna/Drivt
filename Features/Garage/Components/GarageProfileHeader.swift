import SwiftUI

/// Profile strip at the top of Garage: avatar (Google photo, falls back to
/// initials), name, join date, and a logout affordance. Sourced from the
/// signed-in Supabase profile — no mock data here. `profile` may be nil while
/// it loads (or if the fetch fails); `email` is an auth-session fallback for
/// the display name, and logout stays reachable either way.
struct GarageProfileHeader: View {
    let profile: Profile?
    let email: String?
    let onLogout: () -> Void

    @State private var remindersEnabled = ReminderService.isEnabled

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                avatar

                VStack(alignment: .leading, spacing: 3) {
                    Text(displayName)
                        .font(.headline)
                        .foregroundColor(GAC.textMain)
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundColor(GAC.textFaint)
                    }
                }

                Spacer()

                Button {
                    // Profile editing lives with the account/avatar flow, not Garage.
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

            Toggle(isOn: $remindersEnabled) {
                Text("Daily reminder")
                    .font(.caption.weight(.medium))
                    .foregroundColor(GAC.textMuted)
            }
            .tint(GAC.textMain)
            .onChange(of: remindersEnabled) { _, newValue in
                ReminderService.isEnabled = newValue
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
        Circle()
            .fill(GAC.raised)
            .frame(width: 52, height: 52)
            .overlay(
                Group {
                    if let urlString = profile?.avatarURL, let url = URL(string: urlString) {
                        AsyncImage(url: url) { image in
                            image.resizable().scaledToFill()
                        } placeholder: {
                            initialsLabel
                        }
                        .clipShape(Circle())
                    } else {
                        initialsLabel
                    }
                }
            )
            .overlay(Circle().stroke(GAC.border, lineWidth: 1))
    }

    private var initialsLabel: some View {
        Text(initials)
            .font(.system(size: 18, weight: .semibold))
            .foregroundColor(GAC.textMain)
    }

    private var displayName: String {
        profile?.displayName ?? profile?.username ?? email ?? "Driver"
    }

    private var subtitle: String {
        guard let profile else { return "" }
        let handle = profile.username.map { "@\($0)" }
        let joined = "joined \(Self.joinedFormatter.string(from: profile.createdAt))"
        return [handle, joined].compactMap { $0 }.joined(separator: " · ")
    }

    private var initials: String {
        let source = profile?.displayName ?? profile?.username ?? email ?? "?"
        let letters = source
            .split(separator: " ")
            .compactMap { $0.first }
            .prefix(2)
        return letters.isEmpty ? "?" : String(letters).uppercased()
    }

    private static let joinedFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM yyyy"
        return formatter
    }()
}

#Preview {
    GarageProfileHeader(
        profile: Profile(
            id: UUID(),
            username: "sujan",
            displayName: "Sujan K.",
            avatarURL: nil,
            dailyDriverCarID: nil,
            createdAt: .now
        ),
        email: "sujan@example.com",
        onLogout: {}
    )
    .padding(16)
    .background(GAC.bg)
}
