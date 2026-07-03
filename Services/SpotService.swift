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
        color: String?,
        trim: String?,
        imageURL: String?,
        latitude: Double?,
        longitude: Double?,
        locationLabel: String?,
        note: String?,
        verificationStatus: String,
        aiConfidence: Double?,
        countsForPoints: Bool,
        challengeID: UUID? = nil
    ) async throws -> Spot {
        let userID = try await requireUserID()

        struct NewSpot: Encodable {
            let spotter_id: UUID
            let challenge_id: UUID?
            let make: String
            let model: String
            let year: Int?
            let color: String?
            let trim: String?
            let image_url: String?
            let latitude: Double?
            let longitude: Double?
            let location_label: String?
            let note: String?
            let verification_status: String
            let ai_confidence: Double?
            let counts_for_points: Bool
        }

        let payload = NewSpot(
            spotter_id: userID, challenge_id: challengeID,
            make: make, model: model, year: year,
            color: color, trim: trim,
            image_url: imageURL, latitude: latitude, longitude: longitude,
            location_label: locationLabel, note: note,
            verification_status: verificationStatus, ai_confidence: aiConfidence,
            counts_for_points: countsForPoints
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
