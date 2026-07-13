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
    @Binding var scrollToPinID: UUID?
    /// Called with the tapped pin so the host can pan/zoom the map directly
    /// onto its coordinate, not just highlight it in the list.
    let onSelectPin: (MapActivityPin) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 16)
                .padding(.bottom, 4)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        if pins.isEmpty {
                            Text("No activity to show yet.")
                                .font(.subheadline)
                                .foregroundColor(AppColor.textFaint)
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
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                    .padding(.bottom, 24)
                }
                .onChange(of: scrollToPinID) { _, pinID in
                    guard let pinID else { return }
                    withAnimation {
                        proxy.scrollTo(pinID, anchor: .center)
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
