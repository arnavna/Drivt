import Foundation
import Combine

enum GroupMemberRole: String, Codable, Sendable {
    case owner
    case member
}

enum GroupInviteStatus: String, Codable, Sendable {
    case pending
    case accepted
    case declined
}

struct Group: Codable, Identifiable, Sendable {
    let id: UUID
    let name: String
    let ownerID: UUID
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, name
        case ownerID   = "owner_id"
        case createdAt = "created_at"
    }
}

struct GroupMember: Codable, Identifiable, Sendable {
    let id: UUID
    let groupID: UUID
    let userID: UUID
    let role: GroupMemberRole
    let joinedAt: Date
    let profile: MemberProfile?

    enum CodingKeys: String, CodingKey {
        case id, role, profile
        case groupID  = "group_id"
        case userID   = "user_id"
        case joinedAt = "joined_at"
    }

    struct MemberProfile: Codable, Sendable {
        let displayName: String?
        let username: String?
        let avatarURL: String?

        enum CodingKeys: String, CodingKey {
            case displayName = "display_name"
            case username
            case avatarURL   = "avatar_url"
        }

        var label: String    { displayName ?? username ?? "Member" }
        var initials: String {
            let letters = (displayName ?? username ?? "").split(separator: " ").prefix(2).compactMap(\.first)
            return letters.isEmpty ? "?" : String(letters).uppercased()
        }
    }
}

struct GroupInvite: Codable, Identifiable, Sendable {
    let id: UUID
    let groupID: UUID
    let inviterID: UUID
    let inviteeID: UUID
    let status: GroupInviteStatus
    let createdAt: Date
    let group: InviteGroup?
    let inviter: InviterProfile?

    enum CodingKeys: String, CodingKey {
        case id, status, group, inviter
        case groupID   = "group_id"
        case inviterID = "inviter_id"
        case inviteeID = "invitee_id"
        case createdAt = "created_at"
    }

    struct InviteGroup: Codable, Sendable {
        let name: String
    }

    struct InviterProfile: Codable, Sendable {
        let displayName: String?
        let username: String?

        enum CodingKeys: String, CodingKey {
            case displayName = "display_name"
            case username
        }

        var label: String { displayName ?? username ?? "Someone" }
    }
}
