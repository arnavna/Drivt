import Foundation
import Supabase

/// Uploads the device's APNs token to `device_tokens`, keyed on the token
/// itself (not `user_id`) — see the migration's doc comment for why: the
/// same device can end up registered to a different user after
/// sign-out/sign-in, so re-registering must overwrite the previous
/// owner's row rather than create a second one.
struct PushTokenService {

    private func requireUserID() async throws -> UUID {
        try await supabase.auth.session.user.id
    }

    /// `deviceToken` is the raw `Data` handed to
    /// `application(_:didRegisterForRemoteNotificationsWithDeviceToken:)` —
    /// hex-encoded here since APNs tokens are conventionally stored/sent
    /// as lowercase hex strings.
    func registerDeviceToken(_ deviceToken: Data) async throws {
        let userID = try await requireUserID()
        let token = deviceToken.map { String(format: "%02.2hhx", $0) }.joined()

        struct NewDeviceToken: Encodable {
            let user_id: UUID
            let token: String
            let platform: String
            let updated_at: Date
        }
        try await supabase
            .from("device_tokens")
            .upsert(
                NewDeviceToken(user_id: userID, token: token, platform: "ios", updated_at: Date()),
                onConflict: "token"
            )
            .execute()
    }

    /// Called on sign-out so a token doesn't keep pushing a signed-out
    /// user's notifications to a device no longer authenticated as them.
    /// Best-effort by design at the call site (see `AuthService.signOut`) —
    /// a failed cleanup here shouldn't block sign-out itself.
    func removeDeviceToken(_ deviceToken: Data) async throws {
        let token = deviceToken.map { String(format: "%02.2hhx", $0) }.joined()
        try await supabase
            .from("device_tokens")
            .delete()
            .eq("token", value: token)
            .execute()
    }
}
