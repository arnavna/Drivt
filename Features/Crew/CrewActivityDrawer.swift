import SwiftUI
import NukeUI
import Nuke

// MARK: - Bottom drawer: activity feed for the Crew map

struct ActivityDrawerView: View {
    let pins: [MapActivityPin]
    /// Rows to render as highlighted — read-only, the map owns focus/
    /// selection now that tapping a row also drives `onSelectPin`. A single
    /// selected pin highlights one row; a cluster filter highlights every
    /// row shown (they're all members of the tapped cluster).
    let highlightedPinIDs: Set<UUID>
    /// When true, `pins` is already filtered down to one cluster's members —
    /// the header swaps its title for a back button instead.
    let isFilterActive: Bool
    let onBack: () -> Void
    /// Called with the tapped pin so the host can pan/zoom the map directly
    /// onto its coordinate, not just highlight it in the list.
    let onSelectPin: (MapActivityPin) -> Void
    /// True whenever the drawer isn't at its full-height detent — the host
    /// (`CrewMapView`) locks the list so a drag anywhere in the drawer moves
    /// the drawer container itself rather than fighting a second, competing
    /// scroll gesture. Only unlocked at 100% height (cluster filter, or a
    /// manual drag all the way up).
    let isScrollLocked: Bool
    /// Whether another page of the (unfiltered) base feed is available —
    /// drives the trailing loader row below. Callers should pass `false`
    /// whenever `isFilterActive` is true: a cluster filter's `pins` is a
    /// fixed snapshot, not something more pages get appended to.
    let hasMorePages: Bool
    let isLoadingMore: Bool
    let onLoadMore: () -> Void
    /// True while the unfiltered base feed's first page is still in
    /// flight (`MapActivityViewModel.isLoading`) — gates the "No friends
    /// yet" empty state so it can't flash before the fetch has actually
    /// had a chance to return anything.
    let isLoading: Bool
    /// True while a tapped pin/cluster's on-demand detail fetch is still
    /// in flight (`MapActivityViewModel.isLoadingClusterDetails`) — same
    /// gating as `isLoading`, but for the filtered single-pin/cluster
    /// view, where `pins` is empty until `loadClusterDetails(ids:)` lands.
    let isLoadingDetails: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, isFilterActive ? 12 : 16)
                .padding(.bottom, 4)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        if pins.isEmpty && (isLoading || isLoadingDetails) {
                            AppSpinner(size: isLoadingDetails ? 32 : 48)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 40)
                        } else if pins.isEmpty {
                            VStack(spacing: 8) {
                                Image(systemName: "person.2.fill")
                                    .font(.system(size: 60, weight: .light))
                                    .foregroundColor(.secondary)
                                Text("No friends yet")
                                    .font(.headline)
                                    .foregroundColor(.white)
                                Text("Add your first friend to see their activity")
                                    .font(.subheadline)
                                    .foregroundColor(AppColor.textFaint)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 24)
                        } else {
                            ForEach(Array(pins.enumerated()), id: \.element.id) { index, pin in
                                ActivityDrawerRow(pin: pin, isSelected: highlightedPinIDs.contains(pin.id))
                                    .id(pin.id)
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        onSelectPin(pin)
                                    }
                                if index < pins.count - 1 {
                                    Divider().background(AppColor.border).padding(.leading, 66)
                                }
                            }

                            // Bottom loader row — the ONLY paging trigger, same
                            // pattern as `NotificationCenterView`'s. Never shown
                            // while `isFilterActive` (a cluster's `pins` is a
                            // fixed snapshot, not paged) — see `hasMorePages`'s
                            // doc. Its `.onAppear` fires solely because it's the
                            // last lazy child of the LazyVStack.
                            if !isFilterActive && hasMorePages {
                                Button(action: onLoadMore) {
                                    HStack {
                                        Spacer()
                                        if isLoadingMore {
                                            AppSpinner(size: 24)
                                        } else {
                                            Image(systemName: "chevron.compact.down")
                                                .font(.system(size: 20, weight: .semibold))
                                                .foregroundColor(.white)
                                        }
                                        Spacer()
                                    }
                                    .padding(.vertical, 12)
                                    .frame(maxWidth: .infinity)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .disabled(isLoadingMore)
                                .onAppear(perform: onLoadMore)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                    .padding(.bottom, 24)
                }
                .scrollDisabled(isScrollLocked)
                .onChange(of: highlightedPinIDs) { _, newIDs in
                    // Fires on every new pin/cluster selection — the drawer's
                    // height changes with it (see `CrewMapView`'s
                    // `setDrawerDetent`), which can otherwise leave the list
                    // rendering mid-scroll from wherever a previous,
                    // unrelated selection left it, hiding the newly active
                    // cards behind the header. A single selected pin scrolls
                    // to that exact row (`.top`, not `.center`, so it leads
                    // the visible list rather than sitting mid-scroll); a
                    // cluster filter has no one row to anchor on, so it
                    // scrolls to the first member instead. Deselecting
                    // (empty set) leaves the scroll position alone.
                    guard !newIDs.isEmpty else { return }
                    let targetID = newIDs.count == 1 ? newIDs.first : pins.first?.id
                    guard let targetID else { return }
                    withAnimation {
                        proxy.scrollTo(targetID, anchor: .top)
                    }
                }
            }
        }
        .background(AppColor.background)
    }

    @ViewBuilder
    private var header: some View {
        if isFilterActive {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.headline)
                    .foregroundColor(AppColor.textMain)
                    // Apple's 44x44pt minimum tappable-target guideline —
                    // the icon glyph alone was well under that, which is
                    // what made it fiddly to hit cleanly.
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else {
            Text("Activity")
                .font(.headline)
                .foregroundColor(AppColor.textMain)
        }
    }
}

private struct ActivityDrawerRow: View {
    let pin: MapActivityPin
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 12) {
            AvatarView(displayName: pin.actorName, username: nil, avatarURL: pin.avatarURL, size: 42)

            VStack(alignment: .leading, spacing: 3) {
                Text(pin.actorName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(AppColor.textMain)
                Text(pin.activityDescription)
                    .font(.subheadline)
                    .foregroundColor(AppColor.textMuted)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    Text(pin.timeAgo)
                        .font(.caption)
                        .foregroundColor(AppColor.textFaint)
                    if let loc = pin.locationLabel {
                        Text("·").font(.caption).foregroundColor(AppColor.textFaint)
                        Text(loc)
                            .font(.caption)
                            .foregroundColor(AppColor.teal)
                            .lineLimit(1)
                    }
                }
            }

            Spacer()

            if let urlStr = pin.imageURL,
               let url = URL(string: urlStr)?.supabaseThumbnail(width: 48, height: 48) {
                LazyImage(url: url) { state in
                    if let img = state.image {
                        img.resizable().scaledToFill()
                    } else {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(AppColor.raised)
                            .overlay(Image(systemName: "photo").font(.caption).foregroundColor(AppColor.textFaint))
                    }
                }
                .processors([ImageProcessors.Resize(size: CGSize(width: 48, height: 48))])
                .animation(.easeInOut(duration: 0.25))
                .frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, isSelected ? 8 : 0)
        .background(isSelected ? AppColor.raised : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}
