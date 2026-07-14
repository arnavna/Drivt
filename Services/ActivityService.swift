import Foundation
import Supabase

// MARK: - Feed entry (read model, Crew → Home)

/// Decoded result of the home-feed query: an activity row with its
/// related profile, car, spot, and drive joined inline by PostgREST.
/// Convert to `ActivityItem` in `HomeViewModel.toItem(_:)`.
struct ActivityFeedEntry: Codable, Identifiable, Sendable {
    let id: UUID
    let actorID: UUID
    let type: ActivityType
    let createdAt: Date
    let actor: ActorSummary?
    let car: CarSummary?
    let spot: Spot?
    let drive: DriveSummary?
    let modification: ModificationSummary?
    let game: GameSummary?

    enum CodingKeys: String, CodingKey {
        case id, type, actor, car, spot, drive, modification, game
        case actorID   = "actor_id"
        case createdAt = "created_at"
    }

    struct ActorSummary: Codable, Sendable {
        let displayName: String?
        let username: String?
        let avatarURL: String?
        /// Nested join, not a flat column — `activity_location_enabled`
        /// lives on `user_settings` now (see the `20260717000000_user_settings`
        /// migration), not `profiles`. `nil` means the actor has no
        /// `user_settings` row yet, which reads the same as the old
        /// column's DEFAULT false — see `activityLocationEnabled` below.
        let settings: SettingsSummary?
        enum CodingKeys: String, CodingKey {
            case displayName = "display_name"
            case username
            case avatarURL = "avatar_url"
            case settings
        }
        var label: String { displayName ?? username ?? "Someone" }
        /// Whether this actor has opted in to showing their vague
        /// "City, ST" location on their own activity posts — see
        /// `UserService`'s "Activity location" section. Gates
        /// `HomeViewModel.toItem`'s `place` field per-actor.
        var activityLocationEnabled: Bool { settings?.activityLocationEnabled ?? false }

        struct SettingsSummary: Codable, Sendable {
            let activityLocationEnabled: Bool
            enum CodingKeys: String, CodingKey {
                case activityLocationEnabled = "activity_location_enabled"
            }
        }
    }

    struct CarSummary: Codable, Sendable {
        let id: UUID
        let make: String
        let model: String
        let year: Int?
        let color: String?
        let nickname: String?
        let imageURL: String?
        let carType: CarCategory
        enum CodingKeys: String, CodingKey {
            case id, make, model, year, color, nickname
            case imageURL = "image_url"
            case carType  = "car_type"
        }
        var display: String {
            if let year { return "\(year) \(make) \(model)" }
            return "\(make) \(model)"
        }
    }

    struct DriveSummary: Codable, Sendable {
        let distanceMiles: Double?
        enum CodingKeys: String, CodingKey {
            case distanceMiles = "distance_miles"
        }
    }

    struct ModificationSummary: Codable, Sendable {
        let type: ModificationType
        let car: CarSummary?
    }

    /// Joined only for `game_won` rows (see `game_id` on `activities`).
    /// `participants` includes every row in `game_participants` for this
    /// game regardless of status — `HomeViewModel.toItem` filters to
    /// accepted/joined and excludes the winner when building the
    /// "won with Y, Z, and others" list.
    struct GameSummary: Codable, Sendable {
        let id: UUID
        let participants: [ParticipantSummary]

        struct ParticipantSummary: Codable, Sendable {
            let userID: UUID
            let status: String
            let profile: ParticipantProfile?
            enum CodingKeys: String, CodingKey {
                case userID = "user_id"
                case status
                case profile
            }
        }

        /// Deliberately lighter than `ActivityFeedEntry.ActorSummary` — this
        /// join only needs enough to render a name + avatar hook, not the
        /// location-sharing flag that struct also carries.
        struct ParticipantProfile: Codable, Sendable {
            let displayName: String?
            let username: String?
            let avatarURL: String?
            enum CodingKeys: String, CodingKey {
                case displayName = "display_name"
                case username
                case avatarURL   = "avatar_url"
            }
            var label: String { displayName ?? username ?? "Someone" }
        }
    }
}

// MARK: - Map entry (Crew map)

/// Decoded result of the map query: a car_spotted activity from a friend,
/// joined to the actor's profile (for name + sharing flag) and the spot
/// (for coordinates and car label). Convert to `MapActivityPin` in the VM.
struct MapActivityEntry: Codable, Identifiable, Sendable {
    let id: UUID
    let actorID: UUID
    let type: ActivityType
    let createdAt: Date
    let actor: ActorSummary?
    let spot: SpotSummary?

    enum CodingKeys: String, CodingKey {
        case id, type, actor, spot
        case actorID   = "actor_id"
        case createdAt = "created_at"
    }

    struct ActorSummary: Codable, Sendable {
        let displayName: String?
        let username: String?
        let avatarURL: String?
        /// Nested join, not a flat column — `location_sharing_enabled`
        /// lives on `user_settings` now (see the
        /// `20260718000000_user_settings_location_sharing` migration), not
        /// `profiles`. `nil` means the actor has no `user_settings` row
        /// yet, which reads as DEFAULT true — see `locationSharingEnabled`
        /// below.
        let settings: SettingsSummary?
        enum CodingKeys: String, CodingKey {
            case displayName = "display_name"
            case username
            case avatarURL   = "avatar_url"
            case settings
        }
        var name: String { displayName ?? username ?? "Friend" }
        var locationSharingEnabled: Bool { settings?.locationSharingEnabled ?? true }

        struct SettingsSummary: Codable, Sendable {
            let locationSharingEnabled: Bool
            enum CodingKeys: String, CodingKey {
                case locationSharingEnabled = "location_sharing_enabled"
            }
        }
    }

    struct SpotSummary: Codable, Sendable {
        /// `car_spots.id` — distinct from `MapActivityEntry.id` (the
        /// `activities` row). Needed so a tapped pin's `.postDetail` view can
        /// build a real `SpotActivity`/`Spot` (comments key off the activity
        /// id, likes off this one) instead of a wireframe stand-in.
        let id: UUID
        let make: String
        let model: String
        let year: Int?
        let latitude: Double?
        let longitude: Double?
        let locationLabel: String?
        /// Spotter-authored caption — see `Spot.note`. Carried through so
        /// the Map's `.postDetail` card can show it without a second fetch.
        let note: String?
        let imageURL: String?
        let spottedAt: Date
        let carDefinition: SpotCarDefinitionSummary?
        enum CodingKeys: String, CodingKey {
            case id, make, model, year, latitude, longitude, note
            case locationLabel = "location_label"
            case imageURL      = "image_url"
            case spottedAt     = "spotted_at"
            case carDefinition = "car_definition"
        }
    }
}

// MARK: - Service

/// Writes activity rows and reads the home feed.
struct ActivityService {

    private func requireUserID() async throws -> UUID {
        try await supabase.auth.session.user.id
    }

    // MARK: - Write (called by Camera / Garage features)

    func logCarSpotted(carSpotID: UUID) async throws {
        try await insert(type: .carSpotted, carSpotID: carSpotID)
    }

    func logGameWon(gameID: UUID) async throws {
        try await insert(type: .gameWon, gameID: gameID)
    }

    // MARK: - Read (called by HomeViewModel)

    /// Fetches friends-only Home feed activity, newest first, limited to 50
    /// rows. Uses PostgREST embedded joins to pull related profile/car/spot/
    /// game (with participants) in a single round-trip.
    ///
    /// Restricted server-side to the two post types the redesigned Home
    /// feed actually renders (`car_spotted`, `game_won`) — everything else
    /// (car_added, drive_logged, friend_accepted, game_progress,
    /// modification_added) is filtered out in the query itself, not
    /// client-side, so we never pay egress for rows we'd just discard.
    ///
    /// Includes the signed-in user's own activities alongside friends'
    /// (`+ [me]`, same as `fetchMapActivities`) — otherwise the only way to
    /// find your own comments on your own post was Profile → the specific
    /// car → the spot photo, which is buried for something as core as
    /// checking replies on your own feed post.
    func fetchHomeFeed() async throws -> [ActivityFeedEntry] {
        let me = try await requireUserID()

        // Collect accepted friend IDs from both sides of the friendship row.
        async let sentRows: [Friendship] = supabase
            .from("friendships")
            .select()
            .eq("requester_id", value: me)
            .eq("status", value: FriendshipStatus.accepted.rawValue)
            .execute()
            .value

        async let receivedRows: [Friendship] = supabase
            .from("friendships")
            .select()
            .eq("addressee_id", value: me)
            .eq("status", value: FriendshipStatus.accepted.rawValue)
            .execute()
            .value

        let (sent, received) = try await (sentRows, receivedRows)
        let friendIDs = sent.map(\.addresseeID) + received.map(\.requesterID)
        let actorIDs  = (friendIDs + [me]).map { $0.uuidString.lowercased() }

        // Single query: activity rows + related data via PostgREST joins.
        // The `actor:profiles(...)` alias works because actor_id is the only
        // FK from activities → profiles. Same pattern for car / spot / drive.
        let entries: [ActivityFeedEntry] = try await supabase
            .from("activities")
            .select("""
                id, actor_id, type, created_at,
                actor:profiles(display_name, username, avatar_url, settings:user_settings(activity_location_enabled)),
                car:cars(id, make, model, year, color, nickname, image_url, car_type),
                spot:car_spots(id, spotter_id, make, model, year, color, trim, image_url, location_label, note, spotted_at, car_definition:car_definitions(rarity_tier, production_start_year, top_speed_mph)),
                drive:drives(distance_miles),
                modification:car_modifications(type, car:cars(id, make, model, year, color, nickname, image_url, car_type)),
                game:games(id, participants:game_participants(user_id, status, profile:profiles!user_id(display_name, username, avatar_url)))
            """)
            .in("actor_id", values: actorIDs)
            .in("type", values: [ActivityType.carSpotted.rawValue, ActivityType.gameWon.rawValue])
            .order("created_at", ascending: false)
            .limit(50)
            .execute()
            .value

        return entries
    }

    // MARK: - Map (called by MapActivityViewModel)

    /// Fetches recent car-spotted activities from accepted friends (who have location
    /// sharing enabled) plus the current user's own spots. Returns at most 50 entries
    /// from the last 7 days. Client-side filters out entries missing coordinates.
    /// The user's own activities bypass the locationSharingEnabled check.
    ///
    /// The `spot:car_spots(...)` join now pulls `id`/`year`/`note`/`spotted_at`
    /// alongside the fields the map itself renders — `MapActivityViewModel`
    /// uses those to build a full `SpotActivity` per pin, so tapping into
    /// `.postDetail` has real note/like/comment data up front instead of a
    /// second round trip.
    func fetchMapActivities() async throws -> [MapActivityEntry] {
        let me = try await requireUserID()

        async let sentRows: [Friendship] = supabase
            .from("friendships")
            .select()
            .eq("requester_id", value: me)
            .eq("status", value: FriendshipStatus.accepted.rawValue)
            .execute()
            .value

        async let receivedRows: [Friendship] = supabase
            .from("friendships")
            .select()
            .eq("addressee_id", value: me)
            .eq("status", value: FriendshipStatus.accepted.rawValue)
            .execute()
            .value

        let (sent, received) = try await (sentRows, receivedRows)
        let friendIDs = sent.map(\.addresseeID) + received.map(\.requesterID)
        let actorIDs  = (friendIDs + [me]).map { $0.uuidString.lowercased() }

        let formatter = ISO8601DateFormatter()
        let cutoff = formatter.string(from: Date().addingTimeInterval(-7 * 86400))

        let entries: [MapActivityEntry] = try await supabase
            .from("activities")
            .select("""
                id, actor_id, type, created_at,
                actor:profiles(display_name, username, avatar_url, settings:user_settings(location_sharing_enabled)),
                spot:car_spots(id, make, model, year, latitude, longitude, location_label, note, image_url, spotted_at, car_definition:car_definitions(rarity_tier, production_start_year, top_speed_mph))
            """)
            .eq("type", value: ActivityType.carSpotted.rawValue)
            .in("actor_id", values: actorIDs)
            .gte("created_at", value: cutoff)
            .order("created_at", ascending: false)
            .limit(50)
            .execute()
            .value

        return entries.filter {
            let isOwn = $0.actorID == me
            let sharingOK = isOwn || ($0.actor?.locationSharingEnabled == true)
            return sharingOK && $0.spot?.latitude != nil && $0.spot?.longitude != nil
        }
    }

    // MARK: - Garage (called by GarageViewModel)

    /// Maps `car_spots.id` → its `car_spotted` activity row id, for each id
    /// in `spotIDs`. Garage's Spotted grid fetches raw `car_spots` rows
    /// directly (no `activities` join, unlike Home/Map), but comments key
    /// off the activity id, not the spot id — `ActivityCarSpotCard`'s Detail
    /// Mode needs this to build a real `SpotActivity` for a tapped spot. One
    /// flat query so a grid of any size costs one round trip. A spot with no
    /// matching row (an `insert(type: .carSpotted, carSpotID:)` that failed
    /// after the spot itself was created) is simply missing from the
    /// result — callers fall back to the spot's own id, which just means
    /// its comment thread degrades to a friendly "can't load" error rather
    /// than crashing (see `GarageViewModel.spotActivity(for:)`).
    func fetchActivityIDs(forSpotIDs spotIDs: [UUID]) async throws -> [UUID: UUID] {
        guard !spotIDs.isEmpty else { return [:] }
        struct Row: Decodable {
            let id: UUID
            let carSpotID: UUID?
            enum CodingKeys: String, CodingKey {
                case id
                case carSpotID = "car_spot_id"
            }
        }
        let rows: [Row] = try await supabase
            .from("activities")
            .select("id, car_spot_id")
            .eq("type", value: ActivityType.carSpotted.rawValue)
            .in("car_spot_id", values: spotIDs.map { $0.uuidString.lowercased() })
            .execute()
            .value

        var map: [UUID: UUID] = [:]
        for row in rows {
            guard let spotID = row.carSpotID else { continue }
            map[spotID] = row.id
        }
        return map
    }

    // MARK: - Realtime

    /// Creates a configured (but not yet subscribed) channel that calls `onChange`
    /// on every INSERT into the `activities` table.
    /// The channel does not filter by user — the full feed re-fetch inside `onChange`
    /// handles friend filtering correctly via the existing fetchHomeFeed() query.
    ///
    /// Caller must:
    ///   1. `await channel.subscribe()` to start receiving events.
    ///   2. `await supabase.removeChannel(channel)` when done.
    func makeActivitiesChannel(
        userID: UUID,
        onChange: @escaping @Sendable () -> Void
    ) -> RealtimeChannelV2 {
        let channel = supabase.channel("activities-feed-\(userID.uuidString.lowercased())")
        channel.onPostgresChange(
            InsertAction.self, schema: "public", table: "activities"
        ) { _ in onChange() }
        return channel
    }

    // MARK: - Private

    private func insert(
        type: ActivityType,
        carSpotID: UUID? = nil,
        gameID: UUID? = nil
    ) async throws {
        let userID = try await requireUserID()
        struct NewActivity: Encodable {
            let actor_id: UUID
            let type: String
            let car_spot_id: UUID?
            let game_id: UUID?
        }
        let payload = NewActivity(
            actor_id: userID,
            type: type.rawValue,
            car_spot_id: carSpotID,
            game_id: gameID
        )
        try await supabase.from("activities").insert(payload).execute()
    }
}
