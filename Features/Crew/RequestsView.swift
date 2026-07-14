import SwiftUI

private extension Profile {
    var initials: String {
        let name = displayName ?? username ?? ""
        let letters = name.split(separator: " ").prefix(2).compactMap(\.first)
        return letters.isEmpty ? "?" : String(letters).uppercased()
    }
    var label: String {
        displayName ?? username ?? "Unknown"
    }
}

struct RequestsView: View {
    @StateObject private var viewModel = RequestsViewModel()
    @Environment(\.dismiss) private var dismiss
    @State private var previewedUserID: UUID?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    SearchSection(
                        query:        $viewModel.searchQuery,
                        results:      viewModel.searchResults,
                        sentIDs:      viewModel.sentRequestIDs,
                        isSearching:  viewModel.isSearching,
                        onSearch:     { Task { await viewModel.search() } },
                        onSend:       { p in Task { await viewModel.sendRequest(to: p) } },
                        onSelectProfile: { previewedUserID = $0 }
                    )

                    IncomingSection(
                        requests:  viewModel.incomingRequests,
                        isLoading: viewModel.isLoading,
                        onAccept:  { r in Task { await viewModel.acceptRequest(r) } },
                        onDecline: { r in Task { await viewModel.declineRequest(r) } },
                        onSelectProfile: { previewedUserID = $0 }
                    )
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 40)
            }
            .background(AppColor.background)
            .navigationTitle("Friend Requests")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task { await viewModel.load() }
            .alert("Error", isPresented: Binding(
                get: { viewModel.errorMessage != nil },
                set: { if !$0 { viewModel.errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) { viewModel.errorMessage = nil }
            } message: {
                Text(viewModel.errorMessage ?? "")
            }
            .sheet(item: $previewedUserID) { userID in
                ProfilePreviewView(userID: userID)
            }
        }
    }
}

// MARK: - Search by username

private struct SearchSection: View {
    @Binding var query: String
    let results:     [Profile]
    let sentIDs:     Set<UUID>
    let isSearching: Bool
    let onSearch:    () -> Void
    let onSend:      (Profile) -> Void
    let onSelectProfile: (UUID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add a Friend")
                .font(.system(.headline, weight: .semibold))
                .foregroundColor(AppColor.textMain)

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(AppColor.textFaint)
                TextField("Search by username", text: $query)
                    .foregroundColor(AppColor.textMain)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .onSubmit(onSearch)
                    .onChange(of: query) { _, _ in onSearch() }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(AppColor.surface)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppColor.border, lineWidth: 1))

            if isSearching {
                HStack(spacing: 8) {
                    ProgressView().tint(AppColor.textFaint)
                    Text("Searching…")
                        .font(.system(.caption))
                        .foregroundColor(AppColor.textFaint)
                }
                .padding(.vertical, 4)
            } else if !results.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(results.enumerated()), id: \.element.id) { index, profile in
                        SearchResultRow(
                            profile:   profile,
                            isPending: sentIDs.contains(profile.id),
                            onTapAvatar: { onSelectProfile(profile.id) },
                            onSend:    { onSend(profile) }
                        )
                        if index < results.count - 1 {
                            Divider().background(AppColor.border).padding(.leading, 54)
                        }
                    }
                }
                .background(AppColor.surface)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppColor.border, lineWidth: 1))
            } else if !query.trimmingCharacters(in: .whitespaces).isEmpty {
                Text("No users found.")
                    .font(.system(.subheadline))
                    .foregroundColor(AppColor.textFaint)
                    .padding(.vertical, 8)
            }
        }
    }
}

private struct SearchResultRow: View {
    let profile:   Profile
    let isPending: Bool
    let onTapAvatar: () -> Void
    let onSend:    () -> Void

    var body: some View {
        HStack(spacing: 12) {
            AvatarView(profile: profile, size: 38, onTap: onTapAvatar)

            Text(profile.label)
                .font(.system(.subheadline, weight: .semibold))
                .foregroundColor(AppColor.textMain)

            Spacer()

            Button(action: onSend) {
                Text(isPending ? "Sent" : "Add")
                    .font(.system(.caption, weight: .semibold))
                    .foregroundColor(isPending ? AppColor.textMuted : .white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(isPending ? AppColor.raised : AppColor.brakeOrange)
                    .clipShape(Capsule())
            }
            .disabled(isPending)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
    }
}

// MARK: - Incoming requests

private struct IncomingSection: View {
    let requests:  [IncomingRequest]
    let isLoading: Bool
    let onAccept:  (IncomingRequest) -> Void
    let onDecline: (IncomingRequest) -> Void
    let onSelectProfile: (UUID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Incoming")
                .font(.system(.headline, weight: .semibold))
                .foregroundColor(AppColor.textMain)

            if isLoading {
                HStack(spacing: 8) {
                    ProgressView().tint(AppColor.textFaint)
                    Text("Loading…")
                        .font(.system(.caption))
                        .foregroundColor(AppColor.textFaint)
                }
                .padding(.vertical, 8)
            } else if requests.isEmpty {
                Text("No pending requests.")
                    .font(.system(.subheadline))
                    .foregroundColor(AppColor.textFaint)
                    .padding(.vertical, 8)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(requests.enumerated()), id: \.element.id) { index, req in
                        IncomingRow(
                            request:   req,
                            onTapAvatar: { onSelectProfile(req.requester.id) },
                            onAccept:  { onAccept(req) },
                            onDecline: { onDecline(req) }
                        )
                        if index < requests.count - 1 {
                            Divider().background(AppColor.border).padding(.leading, 54)
                        }
                    }
                }
                .background(AppColor.surface)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppColor.border, lineWidth: 1))
            }
        }
    }
}

private struct IncomingRow: View {
    let request:   IncomingRequest
    let onTapAvatar: () -> Void
    let onAccept:  () -> Void
    let onDecline: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            AvatarView(profile: request.requester, size: 38, onTap: onTapAvatar)

            Text(request.requester.label)
                .font(.system(.subheadline, weight: .semibold))
                .foregroundColor(AppColor.textMain)

            Spacer()

            HStack(spacing: 8) {
                Button(action: onDecline) {
                    Text("Decline")
                        .font(.system(.caption, weight: .semibold))
                        .foregroundColor(AppColor.textMuted)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(AppColor.raised)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(AppColor.border, lineWidth: 1))
                }
                Button(action: onAccept) {
                    Text("Accept")
                        .font(.system(.caption, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(AppColor.successGreen)
                        .clipShape(Capsule())
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
    }
}

#Preview {
    RequestsView()
}
