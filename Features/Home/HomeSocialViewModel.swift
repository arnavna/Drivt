import Foundation
import Contacts
import Realtime
import Combine
import Auth
import Supabase

// MARK: - Contact suggestion (local to Home's invite section)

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

// MARK: - ViewModel

/// Drives the Home page's "Invite Friends" entry and "Friend Requests"
/// banner. Owns suggested friends, device-contact fallback suggestions, and
/// the incoming-request count, with a realtime subscription so the banner
/// updates live when a request arrives.
@MainActor
final class HomeSocialViewModel: ObservableObject {
    @Published var suggestedFriends: [Profile] = []
    @Published var incomingRequests: [IncomingRequest] = []
    @Published var pendingIDs: Set<UUID> = []
    @Published var contactSuggestions: [ContactSuggestion] = []
    @Published var contactsStatus: CNAuthorizationStatus = CNContactStore.authorizationStatus(for: .contacts)
    @Published var isLoading = false
    @Published var errorMessage: String?

    private let service = FriendService()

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
    /// so `.task` (on appear) and the realtime callback racing each other
    /// can't interleave and overwrite state out of order.
    private var loadTask: Task<Void, Never>?

    deinit {
        // Safety net: if stop() was never called, clean up the channel.
        if let channel = requestsChannel {
            Task { await supabase.removeChannel(channel) }
        }
    }

    // MARK: - Lifecycle (called by HomeView)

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
            async let friends  = service.fetchSuggestedFriends()
            async let requests = service.fetchIncomingRequests()

            let (f, r) = try await (friends, requests)
            try Task.checkCancellation()
            suggestedFriends = f
            incomingRequests = r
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
