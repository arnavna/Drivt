import Foundation
import Combine

/// A row in `groups` — a minimal, real group, distinct from the Crew
/// tab's `CrewGroup` (which remains 100% static mock data with no table).
/// Exists so a `Game` can be created against a group and its members
/// bulk-invited. TODO: the Crew tab could eventually read/write these
/// same tables instead of its mock data — not done here.
///
/// Named `PlayerGroup`, not `Group` — SwiftUI's own `Group` view
/// container is used throughout this codebase, and since Swift doesn't
/// require per-file imports between files in the same module, a bare
/// `Group` type here would collide with it everywhere, not just in this
/// feature's own files.
struct PlayerGroup: Identifiable, Sendable, Equatable {
    let id: UUID
    var name: String
    let creatorID: UUID
    let createdAt: Date
    /// Not decoded from `groups` directly — always constructed alongside a
    /// `GroupService.fetchMyGroups()` row, which already computes this via
    /// a separate `group_members` count query.
    var memberCount: Int
}
