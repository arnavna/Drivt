import Foundation
import Supabase

/// Creates a `car_spots` row — the final write of the camera spotting flow,
/// after photo upload, plate blur, AI recognition/confirmation, and vague
/// location are all resolved.
struct SpotService {

    private func requireUserID() async throws -> UUID {
        try await supabase.auth.session.user.id
    }

    @discardableResult
    func createSpot(
        make: String,
        model: String,
        year: Int?,
        imageURL: String?,
        latitude: Double?,
        longitude: Double?,
        locationLabel: String?,
        note: String?,
        challengeID: UUID? = nil
    ) async throws -> Spot {
        let userID = try await requireUserID()

        struct NewSpot: Encodable {
            let spotter_id: UUID
            let challenge_id: UUID?
            let make: String
            let model: String
            let year: Int?
            let image_url: String?
            let latitude: Double?
            let longitude: Double?
            let location_label: String?
            let note: String?
        }

        let payload = NewSpot(
            spotter_id: userID, challenge_id: challengeID,
            make: make, model: model, year: year,
            image_url: imageURL, latitude: latitude, longitude: longitude,
            location_label: locationLabel, note: note
        )

        return try await supabase
            .from("car_spots")
            .insert(payload)
            .select()
            .single()
            .execute()
            .value
    }
}
