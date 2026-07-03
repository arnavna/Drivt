import Foundation
import Supabase

/// Writes rows to `activities` (the unified Home feed) when a car is
/// spotted or added to the garage. This feature only ever *writes* here —
/// reading/joining rows into feed copy belongs to the Home feature.
struct ActivityService {

    private func requireUserID() async throws -> UUID {
        try await supabase.auth.session.user.id
    }

    func logCarSpotted(carSpotID: UUID) async throws {
        try await insert(type: .carSpotted, carSpotID: carSpotID)
    }

    func logCarAdded(carID: UUID) async throws {
        try await insert(type: .carAdded, carID: carID)
    }

    private func insert(type: ActivityType, carID: UUID? = nil, carSpotID: UUID? = nil) async throws {
        let userID = try await requireUserID()
        struct NewActivity: Encodable {
            let actor_id: UUID
            let type: String
            let car_id: UUID?
            let car_spot_id: UUID?
        }
        let payload = NewActivity(actor_id: userID, type: type.rawValue, car_id: carID, car_spot_id: carSpotID)
        try await supabase.from("activities").insert(payload).execute()
    }
}
