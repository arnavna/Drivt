import Foundation
import Supabase
import Combine

/// Reads/writes the signed-in user's garage (`cars` table — both
/// `car_type == .owned` and `.dream` rows live here) and fetches their
/// spotted-cars catalog (read-only, from `car_spots`).
///
/// Daily driver is stored on `profiles.daily_driver_car_id`, not on
/// `cars` — see `setDailyDriver`.
final class GarageService {

    private func requireUserID() async throws -> UUID {
        try await supabase.auth.session.user.id
    }

    // MARK: - Cars (owned + dream)

    /// Fetches all of the signed-in user's cars ordered by sort_order, then
    /// created_at as a tiebreaker for rows that share the same sort_order
    /// (e.g. before the first reorder-save normalises the values).
    /// Both categories come back together — split by `car.carType`.
    func fetchCars() async throws -> [GarageCar] {
        let userID = try await requireUserID()
        return try await supabase
            .from("cars")
            .select()
            .eq("owner_id", value: userID)
            .order("sort_order", ascending: true)
            .order("created_at", ascending: true)
            .execute()
            .value
    }

    /// Rewrites sort_order for every car in `orderedIDs` so that index 0 is
    /// the daily driver. Called once when the user taps "Done" in reorder
    /// mode — all individual swaps are local-only until then.
    func updateSortOrder(orderedIDs: [UUID]) async throws {
        struct SortUpdate: Encodable {
            let id: UUID
            let sort_order: Int
        }
        for (index, carID) in orderedIDs.enumerated() {
            try await supabase
                .from("cars")
                .update(SortUpdate(id: carID, sort_order: index))
                .eq("id", value: carID)
                .execute()
        }
    }

    @discardableResult
    func addCar(
        category: CarCategory,
        make: String,
        model: String,
        year: Int?,
        color: String?,
        nickname: String?,
        notes: String?,
        imageURL: String?,
        usesSilhouette: Bool = false
    ) async throws -> GarageCar {
        let userID = try await requireUserID()

        struct NewCar: Encodable {
            let owner_id: UUID
            let car_type: String
            let make: String
            let model: String
            let year: Int?
            let color: String?
            let nickname: String?
            let notes: String?
            let image_url: String?
            let use_silhouette: Bool
        }

        let payload = NewCar(
            owner_id: userID,
            car_type: category.rawValue,
            make: make,
            model: model,
            year: year,
            color: color,
            nickname: nickname,
            notes: notes,
            image_url: imageURL,
            use_silhouette: usesSilhouette
        )

        let car: GarageCar = try await supabase
            .from("cars")
            .insert(payload)
            .select()
            .single()
            .execute()
            .value

        return car
    }

    @discardableResult
    func updateCar(
        id: UUID,
        make: String,
        model: String,
        year: Int?,
        color: String?,
        nickname: String?,
        notes: String?,
        imageURL: String?,
        usesSilhouette: Bool = false
    ) async throws -> GarageCar {
        struct CarUpdate: Encodable {
            let make: String
            let model: String
            let year: Int?
            let color: String?
            let nickname: String?
            let notes: String?
            let image_url: String?
            let use_silhouette: Bool

            enum CodingKeys: String, CodingKey {
                case make, model, year, color, nickname, notes, image_url, use_silhouette
            }

            /// Compiler-synthesized `Encodable` uses `encodeIfPresent` for
            /// Optionals, which *omits the key* for `nil` rather than
            /// writing JSON `null`. PostgREST treats a missing key in a
            /// PATCH body as "leave this column alone," not "clear it" — so
            /// passing `nil` to clear `year`/`nickname`/`notes` silently did
            /// nothing. Explicitly encoding `null` for `nil` optionals here
            /// makes clearing these fields actually reach the database.
            func encode(to encoder: Encoder) throws {
                var container = encoder.container(keyedBy: CodingKeys.self)
                try container.encode(make, forKey: .make)
                try container.encode(model, forKey: .model)
                try Self.encodeNullable(year, forKey: .year, in: &container)
                try Self.encodeNullable(color, forKey: .color, in: &container)
                try Self.encodeNullable(nickname, forKey: .nickname, in: &container)
                try Self.encodeNullable(notes, forKey: .notes, in: &container)
                try Self.encodeNullable(image_url, forKey: .image_url, in: &container)
                try container.encode(use_silhouette, forKey: .use_silhouette)
            }

            private static func encodeNullable<T: Encodable>(
                _ value: T?, forKey key: CodingKeys, in container: inout KeyedEncodingContainer<CodingKeys>
            ) throws {
                if let value {
                    try container.encode(value, forKey: key)
                } else {
                    try container.encodeNil(forKey: key)
                }
            }
        }

        let payload = CarUpdate(
            make: make, model: model, year: year, color: color,
            nickname: nickname, notes: notes, image_url: imageURL,
            use_silhouette: usesSilhouette
        )

        return try await supabase
            .from("cars")
            .update(payload)
            .eq("id", value: id)
            .select()
            .single()
            .execute()
            .value
    }

    func deleteCar(id: UUID) async throws {
        try await supabase
            .from("cars")
            .delete()
            .eq("id", value: id)
            .execute()
    }

    /// Sets (or clears, passing `nil`) the signed-in user's daily driver.
    func setDailyDriver(carID: UUID?) async throws {
        let userID = try await requireUserID()
        struct DailyDriverUpdate: Encodable {
            let daily_driver_car_id: UUID?
        }
        try await supabase
            .from("profiles")
            .update(DailyDriverUpdate(daily_driver_car_id: carID))
            .eq("id", value: userID)
            .execute()
    }

    // MARK: - Spotted cars (read-only)

    /// Rows per page (most recent first) — the Spotted grid is 3 columns
    /// wide, so this is a multiple of 3 (3 full rows) rather than an
    /// arbitrary round number, same reasoning as `ActivityService.homeFeedPageSize`
    /// but sized to the grid it backs. `GarageViewModel` drives `page` and
    /// stops paging once a page comes back short. `spotsCount` (a separate
    /// head-only count query) still reports the true total regardless of
    /// how many pages have been loaded.
    static let spotsPageSize = 9

    /// Fetches one page of the signed-in user's spotted-car catalog, most
    /// recent first.
    func fetchSpots(page: Int) async throws -> [Spot] {
        let userID = try await requireUserID()
        let from = page * Self.spotsPageSize
        let to = from + Self.spotsPageSize - 1
        return try await supabase
            .from("car_spots")
            .select("*, car_definition:car_definitions(rarity_tier, production_start_year, top_speed_mph, country_of_origin)")
            .eq("spotter_id", value: userID)
            .order("spotted_at", ascending: false)
            .range(from: from, to: to)
            .execute()
            .value
    }

    // MARK: - Modifications

    /// Fetches all modifications for a single car, newest first.
    func fetchModifications(for carID: UUID) async throws -> [CarModification] {
        try await supabase
            .from("car_modifications")
            .select()
            .eq("car_id", value: carID)
            .order("created_at", ascending: false)
            .execute()
            .value
    }

    /// Batch-fetches modifications for multiple cars in one round-trip.
    /// Returns an empty array (not an error) when `carIDs` is empty.
    func fetchModifications(carIDs: [UUID]) async throws -> [CarModification] {
        guard !carIDs.isEmpty else { return [] }
        return try await supabase
            .from("car_modifications")
            .select()
            .in("car_id", values: carIDs.map { $0.uuidString.lowercased() })
            .order("created_at", ascending: false)
            .execute()
            .value
    }

    @discardableResult
    func addModification(
        carID: UUID,
        type: ModificationType,
        notes: String?
    ) async throws -> CarModification {
        let userID = try await requireUserID()
        struct NewMod: Encodable {
            let car_id: UUID
            let owner_id: UUID
            let type: String
            let notes: String?
        }
        let mod: CarModification = try await supabase
            .from("car_modifications")
            .insert(NewMod(car_id: carID, owner_id: userID, type: type.rawValue, notes: notes))
            .select()
            .single()
            .execute()
            .value

        return mod
    }

    func removeModification(id: UUID) async throws {
        try await supabase
            .from("car_modifications")
            .delete()
            .eq("id", value: id)
            .execute()
    }

    // MARK: - Stats

    /// Count of accepted friendships involving the signed-in user, for the
    /// Garage stats row. `friendships` RLS only returns rows the caller is
    /// part of, so this is already scoped correctly.
    func fetchFriendsCount() async throws -> Int {
        let userID = try await requireUserID()
        struct FriendshipRow: Decodable { let id: UUID }
        let rows: [FriendshipRow] = try await supabase
            .from("friendships")
            .select("id")
            .eq("status", value: "accepted")
            .or("requester_id.eq.\(userID),addressee_id.eq.\(userID)")
            .execute()
            .value
        return rows.count
    }

    // MARK: - Other users (profile preview)

    /// Fetches an arbitrary user's cars (not the signed-in user's) — both
    /// owned and dream, same as `fetchCars()` — for the unified Garage-style
    /// profile screen reached from a profile preview.
    func fetchCars(ownerID: UUID) async throws -> [GarageCar] {
        try await supabase
            .from("cars")
            .select()
            .eq("owner_id", value: ownerID)
            .order("sort_order", ascending: true)
            .order("created_at", ascending: true)
            .execute()
            .value
    }

    /// Fetches one page of an arbitrary user's spotted-car catalog, most
    /// recent first — the other-user counterpart to `fetchSpots(page:)`.
    func fetchSpots(spotterID: UUID, page: Int) async throws -> [Spot] {
        let from = page * Self.spotsPageSize
        let to = from + Self.spotsPageSize - 1
        return try await supabase
            .from("car_spots")
            .select("*, car_definition:car_definitions(rarity_tier, production_start_year, top_speed_mph, country_of_origin)")
            .eq("spotter_id", value: spotterID)
            .order("spotted_at", ascending: false)
            .range(from: from, to: to)
            .execute()
            .value
    }

    /// Count of `ownerID`'s owned cars, for the profile preview's stats row.
    func fetchCarsCount(ownerID: UUID) async throws -> Int {
        let response = try await supabase
            .from("cars")
            .select("id", head: true, count: .exact)
            .eq("owner_id", value: ownerID)
            .eq("car_type", value: CarCategory.owned.rawValue)
            .execute()
        return response.count ?? 0
    }

    /// Count of `spotterID`'s total spots, for the profile preview's stats row.
    func fetchSpotsCount(spotterID: UUID) async throws -> Int {
        let response = try await supabase
            .from("car_spots")
            .select("id", head: true, count: .exact)
            .eq("spotter_id", value: spotterID)
            .execute()
        return response.count ?? 0
    }

    /// `spotterID`'s most recent spots, most recent first — for the profile
    /// preview's "recent activity" section.
    func fetchRecentSpots(spotterID: UUID, limit: Int) async throws -> [Spot] {
        try await supabase
            .from("car_spots")
            .select()
            .eq("spotter_id", value: spotterID)
            .order("spotted_at", ascending: false)
            .limit(limit)
            .execute()
            .value
    }
}
