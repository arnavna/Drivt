import Foundation
import Contacts
import Combine

// MARK: - Contact suggestion (local to Crew)

struct ContactSuggestion: Identifiable {
    let id = UUID()
    let name: String
    let phone: String?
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

    private let service = FriendService()

    // MARK: - Load

    func load() async {
        isLoading = true
        errorMessage = nil
        do {
            async let friends  = service.fetchSuggestedFriends()
            async let requests = service.fetchIncomingRequests()
            (suggestedFriends, incomingRequests) = try await (friends, requests)
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false

        // Fall back to contacts when the app has no friend suggestions.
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

    // MARK: - Private helpers

    private func loadContactsIfPermitted() async {
        let status = CNContactStore.authorizationStatus(for: .contacts)
        contactsStatus = status
        if status == .authorized { await loadContacts() }
    }

    private func loadContacts() async {
        // CNContactStore.enumerateContacts is synchronous — run off main thread.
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
                let name = [contact.givenName, contact.familyName]
                    .filter { !$0.isEmpty }
                    .joined(separator: " ")
                guard !name.isEmpty else { return }
                let phone = contact.phoneNumbers.first?.value.stringValue
                results.append(ContactSuggestion(name: name, phone: phone))
            }
            return results.sorted { $0.name < $1.name }
        }.value

        contactSuggestions = suggestions
    }
}
