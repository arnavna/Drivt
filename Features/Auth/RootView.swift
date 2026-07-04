import SwiftUI
import Auth

/// App root. Branches on the auth session: RootTabView when signed in, LoginView when not.
///
/// AuthService restores any persisted session on launch (via its authStateChanges
/// listener), so a returning user lands straight on the tabs and skips login.
struct RootView: View {
    @StateObject private var auth = AuthService()

    var body: some View {
        SwiftUI.Group {
            if auth.session != nil {
                RootTabView()
            } else {
                LoginView()
            }
        }
        .environmentObject(auth)
    }
}
