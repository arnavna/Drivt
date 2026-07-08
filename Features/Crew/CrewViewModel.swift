import Foundation
import Contacts
import Realtime
import Combine
import Auth
import Supabase

// MARK: - Contact suggestion (local to Crew)

struct ContactSuggestion: Identifiable {
    let id = UUID()
    let givenName: String
    let familyName: String
    let phone: String?

    var name: String {
        [givenName, familyName].filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// First letter of first + last name (e.g. "AG" for "Aadi Gupta"),
    /// falling back to just the given-name initial if there's no last name.
    var initials: String {
        let first = givenName.prefix(1)
        let last  = familyName.prefix(1)
        return last.isEmpty ? first.uppercased() : "\(first)\(last)".uppercased()
    }
}

// MARK: - Group display item (ViewModel-layer aggregate for GroupsSection)

struct GroupDisplayItem: Identifiable {
    var id: UUID { group.id }
    let group: Group
    let memberCount: Int
    let role: GroupMemberRole
}

// MARK: - ViewModel

@MainActor
final class CrewViewModel: ObservableObject {
    @Published var suggestedFriends: [Profile] = []
    @Published var incomingRequests: [IncomingRequest] = []
    @Published var pendingIDs: Set<UUID> = []
    @Published var contactSuggestions: [ContactSuggestion] = []
    @Published var contactsStatus: CNAuthorizationStatus = CNContactStore.authorizationStatus(for: .contacts)
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var groups: [GroupDisplayItem] = []
    @Published var groupInvites: [GroupInvite] = []
    @Published var acceptedFriends: [Profile] = []

    private let service      = FriendService()
    private let groupService = GroupService()

    // MARK: - Invite link

    /// Single source of truth for the invite link — both the top "Invite"
    /// ShareLink and each contact's iMessage invite call this so the two
    /// sharing paths always produce the exact same link/message.
    func inviteLink(referrerID: UUID) -> URL {
        ReferralService.inviteLinkHTTPSFallback(referrerID: referrerID)
    }

    func inviteMessage(referrerID: UUID) -> String {
        "Hey! Join me on Apex -- the car social app for local drives and car meets.\n\n\(inviteLink(referrerID: referrerID).absoluteString)"
    }

    // Holds the active realtime channel. Nil when not subscribed.
    private var requestsChannel: RealtimeChannelV2?

    /// The in-flight `load()` call, if any — cancelled before a new one starts
    /// so `.task` (on appear), the Requests sheet's `.onDisappear` refresh, and
    /// the realtime callback racing each other can't interleave and overwrite
    /// state out of order.
    private var loadTask: Task<Void, Never>?

    deinit {
        // Safety net: if stop() was never called, clean up the channel.
        if let channel = requestsChannel {
            Task { await supabase.removeChannel(channel) }
        }
    }

    // MARK: - Lifecycle (called by CrewView)

    /// Loads initial data then starts the realtime subscription.
    /// Call this from `.task { }` in the view so it is automatically
    /// cancelled (and the view disappears) when the task is torn down.
    func start() async {
        await load()
        await subscribeToFriendships()
    }

    /// Removes the realtime channel. Call from `.onDisappear { }` in the view.
    func stop() async {
        guard let channel = requestsChannel else { return }
        await supabase.removeChannel(channel)
        requestsChannel = nil
    }

    // MARK: - Load

    func load() async {
        loadTask?.cancel()
        let task = Task { [weak self] in
            guard let self else { return }
            await self.performLoad()
        }
        loadTask = task
        await task.value
    }

    private func performLoad() async {
        isLoading = true
        defer { isLoading = false }
        await runCatchingCancellation {
            async let friends   = service.fetchSuggestedFriends()
            async let requests  = service.fetchIncomingRequests()
            async let rawGroups = groupService.fetchMyGroups()
            async let invites   = groupService.fetchIncomingGroupInvites()
            async let myFriends = groupService.fetchMyFriends()

            let (f, r, g, i, mf) = try await (friends, requests, rawGroups, invites, myFriends)
            try Task.checkCancellation()
            suggestedFriends = f
            incomingRequests = r
            groups           = g.map { GroupDisplayItem(group: $0.group, memberCount: $0.memberCount, role: $0.role) }
            groupInvites     = i
            acceptedFriends  = mf
            errorMessage = nil
        } onError: { message in
            self.errorMessage = message
        }

        guard !Task.isCancelled else { return }
        if suggestedFriends.isEmpty {
            await loadContactsIfPermitted()
        }
    }

    // MARK: - Send request

    func sendFriendRequest(to profile: Profile) async {
        guard !pendingIDs.contains(profile.id) else { return }
        pendingIDs.insert(profile.id)
        do {
            try await service.sendFriendRequest(to: profile.id)
        } catch {
            pendingIDs.remove(profile.id)
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Accept / Decline

    func acceptRequest(_ incoming: IncomingRequest) async {
        do {
            try await service.acceptRequest(incoming.friendship)
            incomingRequests.removeAll { $0.id == incoming.id }
            suggestedFriends.removeAll  { $0.id == incoming.requester.id }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func declineRequest(_ incoming: IncomingRequest) async {
        do {
            try await service.declineRequest(incoming.friendship)
            incomingRequests.removeAll { $0.id == incoming.id }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Groups

    func createGroup(name: String, inviteFriendIDs: [UUID]) async {
        do {
            let group = try await groupService.createGroup(name: name)
            for friendID in inviteFriendIDs {
                try? await groupService.inviteFriend(groupID: group.id, userID: friendID)
            }
            await reloadGroups()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func acceptGroupInvite(_ invite: GroupInvite) async {
        do {
            try await groupService.acceptGroupInvite(invite)
            groupInvites.removeAll { $0.id == invite.id }
            await reloadGroups()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func declineGroupInvite(_ invite: GroupInvite) async {
        do {
            try await groupService.declineGroupInvite(invite)
            groupInvites.removeAll { $0.id == invite.id }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func reloadGroups() async {
        guard let rawGroups = try? await groupService.fetchMyGroups() else { return }
        groups = rawGroups.map { GroupDisplayItem(group: $0.group, memberCount: $0.memberCount, role: $0.role) }
    }

    // MARK: - Contacts

    func requestContactsAccess() async {
        do {
            let granted = try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Bool, Error>) in
                CNContactStore().requestAccess(for: .contacts) { granted, error in
                    if let error { cont.resume(throwing: error) }
                    else { cont.resume(returning: granted) }
                }
            }
            contactsStatus = CNContactStore.authorizationStatus(for: .contacts)
            if granted { await loadContacts() }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Realtime

    private func subscribeToFriendships() async {
        guard let myID = try? await supabase.auth.session.user.id else { return }

        let channel = service.makeIncomingRequestsChannel(userID: myID) {
            // Called from a background thread by the Realtime system.
            // Hop to MainActor before touching any @Published state.
            Task { @MainActor [weak self] in
                guard let self, !self.isLoading else { return }
                await self.load()
            }
        }

        await channel.subscribe()
        requestsChannel = channel
    }

    // MARK: - Private helpers

    private func loadContactsIfPermitted() async {
        let status = CNContactStore.authorizationStatus(for: .contacts)
        contactsStatus = status
        if status == .authorized { await loadContacts() }
    }

    private func loadContacts() async {
        let suggestions: [ContactSuggestion] = await Task.detached(priority: .userInitiated) {
            let store = CNContactStore()
            let keys = [
                CNContactGivenNameKey,
                CNContactFamilyNameKey,
                CNContactPhoneNumbersKey
            ] as [CNKeyDescriptor]
            let request = CNContactFetchRequest(keysToFetch: keys)

            var results: [ContactSuggestion] = []
            try? store.enumerateContacts(with: request) { contact, _ in
                guard !contact.givenName.isEmpty || !contact.familyName.isEmpty else { return }
                let phone = contact.phoneNumbers.first?.value.stringValue
                results.append(ContactSuggestion(givenName: contact.givenName, familyName: contact.familyName, phone: phone))
            }
            // Contacts with a phone number can be invited via SMS right away,
            // so surface them first; alphabetical within each group.
            return results.sorted {
                if ($0.phone != nil) != ($1.phone != nil) { return $0.phone != nil }
                return $0.name < $1.name
            }
        }.value

        contactSuggestions = suggestions
    }
}
