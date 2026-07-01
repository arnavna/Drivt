import Foundation

struct UserProfile: Codable, Identifiable, Equatable {
    let id: UUID
    let username: String
    let fullName: String?
    let avatarUrl: String?
    let carLabel: String?

    enum CodingKeys: String, CodingKey {
        case id
        case username
        case fullName  = "full_name"
        case avatarUrl = "avatar_url"
        case carLabel  = "car_label"
    }

    var displayName: String { fullName ?? username }
    var initials: String { String(displayName.prefix(1)).uppercased() }
}
