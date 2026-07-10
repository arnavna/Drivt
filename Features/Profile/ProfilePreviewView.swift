import SwiftUI

/// Lets call sites present `ProfilePreviewView` with `.sheet(item:)` keyed
/// directly on a tapped avatar's user id, without a wrapper struct.
extension UUID: Identifiable {
    public var id: UUID { self }
}

/// Other-user profile preview — opened by tapping any avatar across the app
/// (Home feed, leaderboards, friend/group cards). Thin wrapper around
/// `GarageView`, which now handles both "my garage" (tab-bar entry point,
/// `userID: nil`) and "someone else's garage" (this sheet, `userID:` set) in
/// one shared layout — see `GarageViewModel.isCurrentUser`/`isPrivate`/
/// `isFriends` for how edit affordances and the privacy lock are gated.
struct ProfilePreviewView: View {
    let userID: UUID
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            GarageView(userID: userID)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { dismiss() }
                    }
                }
        }
        .preferredColorScheme(.dark)
    }
}

#Preview {
    ProfilePreviewView(userID: UUID())
}
