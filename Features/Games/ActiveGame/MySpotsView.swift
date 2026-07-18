import SwiftUI
import NukeUI
import Nuke

/// "Game Spots" — every car claimed in a Spot Race game, grouped by
/// rarity, with a Mine / Everyone toggle. Deliberately its own screen,
/// not an inline accordion on `ActiveGameView`: the whole point is
/// keeping the active game page uncluttered no matter how many cars
/// someone has spotted, and a long list needs its own room that an
/// inline expansion or a bottom sheet doesn't comfortably have.
///
/// Title is always "Game Spots", not split by `repeatPolicy` — a prior
/// version showed "Your Spots" for Standard-mode games, but both your own
/// and everyone's spots are always visible here (via the Mine/Everyone
/// toggle) regardless of mode, so a single title is both simpler and more
/// accurate.
struct MySpotsView: View {
    @StateObject private var viewModel: MySpotsViewModel
    private let title = "Game Spots"
    @State private var previewedSpot: SpotActivity?
    /// Tier-section titles currently expanded past the default preview
    /// count — see `visibleEntries(for:)`. Keyed by the group's own
    /// `title` string (not `RarityTier`, since the "Unrated" group isn't
    /// one), consistent with `groupedByRarity`'s own `id: \.title`.
    @State private var expandedTiers: Set<String> = []
    private let sectionPreviewCount = 4
    @Environment(\.dismiss) private var dismiss

    init(gameID: UUID) {
        _viewModel = StateObject(wrappedValue: MySpotsViewModel(gameID: gameID))
    }

    var body: some View {
        ZStack {
            GC.bg.ignoresSafeArea()

            if viewModel.isLoading && viewModel.entries.isEmpty {
                AppSpinner(size: 44)
            } else if viewModel.entries.isEmpty {
                emptyState
            } else {
                content
            }
        }
        // Whole nav bar hidden, not just the title — see `ActiveGameView`'s
        // matching comment. `headerRow` below is the in-content
        // replacement, and scrolls away with everything else.
        .toolbar(.hidden, for: .navigationBar)
        // `.task(id:)`, not a plain `.task` + `.onChange(of: scope)` pair
        // — the old version spawned a detached, uncancelled `Task` per
        // scope change, so rapidly flipping Mine/Everyone could race and
        // leave `entries` populated from whichever response landed last,
        // not whichever scope the segmented control currently shows.
        // `.task(id:)` auto-cancels the in-flight load when `scope`
        // changes again before it finishes, and already covers the
        // initial load — no separate `.task { }` needed.
        .task(id: viewModel.scope) { await viewModel.load() }
        .refreshable { await viewModel.load() }
        .sheet(item: $previewedSpot) { spotActivity in
            GameSpotDetailSheet(spotActivity: spotActivity)
        }
    }

    // MARK: - Back button + title

    /// In-content replacement for the hidden system nav bar (title + back
    /// button) — see the `.toolbar(.hidden, for: .navigationBar)` comment
    /// in `body`.
    private var headerRow: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(GC.textMain)
                    .frame(width: 36, height: 36)
                    .background(.thinMaterial, in: Circle())
            }
            .buttonStyle(.plain)
            Spacer()
            Text(title)
                .font(.headline.weight(.bold))
                .foregroundColor(GC.textMain)
            Spacer()
            Color.clear.frame(width: 36, height: 36)
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }

    // MARK: - Empty state

    private var emptyState: some View {
        VStack(spacing: 14) {
            headerRow

            scopePicker
                .padding(.horizontal, 16)

            Spacer()
            VStack(spacing: 10) {
                Image(systemName: "car.side.fill")
                    .font(.system(size: 32))
                    .foregroundColor(GC.textFaint)
                Text(viewModel.scope == .mine ? "No spots yet. Go spot something!" : "Nobody's claimed a car yet.")
                    .font(.subheadline)
                    .foregroundColor(GC.textMuted)
            }
            Spacer()
        }
        .padding(.top, 12)
    }

    // MARK: - Content

    /// A Mine↔Everyone switch is handled by diffing, not by tearing the
    /// tree down: entries carry stable, unique ids (`groupedByRarity` keys
    /// by `\.title`, rows are `Identifiable` by `game_spot_entries.id`), so
    /// SwiftUI reconciles the two scopes correctly on its own. An earlier
    /// version forced a rebuild with `.id(viewModel.scope)` on the
    /// `ScrollView`, but destroying and recreating the whole scroll tree
    /// while the content height changed collapsed SwiftUI's scroll anchors
    /// and sent the view into an infinite scroll-offset oscillation. Instead
    /// the `ScrollViewReader` below keeps the container (and its offset
    /// machinery) alive and just resets to the top on scope change — see the
    /// `.onChange(of: viewModel.scope)`.
    private var content: some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    headerRow
                        .id("top")
                        .padding(.bottom, 8)

                    scopePicker
                        .padding(.horizontal, 16)
                        .padding(.bottom, 4)
                        .background(GC.bg)

                    ForEach(viewModel.groupedByRarity, id: \.title) { group in
                        Section {
                            ForEach(visibleEntries(for: group)) { entry in
                                spotRow(entry)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 6)
                            }
                            if group.entries.count > sectionPreviewCount {
                                showAllButton(for: group)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 6)
                            }
                        } header: {
                            // All entries in a group share one tier by
                            // construction (grouped by tier upstream in
                            // `groupedByRarity`) — `nil` for "Unrated", where
                            // every entry's own `rarityTier` is also `nil`.
                            sectionHeader(group.title, tier: group.entries.first?.rarityTier)
                        }
                    }

                    Spacer(minLength: 24)
                }
            }
            // Reset expand state and scroll position together on a scope
            // switch — collapses every section back to its preview count and
            // returns to the top, so the incoming scope always starts from a
            // clean, short layout instead of inheriting the other scope's
            // deep offset.
            .onChange(of: viewModel.scope) { _, _ in
                expandedTiers.removeAll()
                proxy.scrollTo("top", anchor: .top)
            }
        }
    }

    private var scopePicker: some View {
        Picker("Scope", selection: $viewModel.scope) {
            Text("Mine").tag(MySpotsViewModel.Scope.mine)
            Text("Everyone").tag(MySpotsViewModel.Scope.everyone)
        }
        .pickerStyle(.segmented)
    }

    /// Header text renders directly in the tier's own color — combined
    /// with each row's rarity stripe/thumbnail border (see `spotRow`),
    /// that's now enough to communicate tier without a per-row pill badge.
    private func sectionHeader(_ title: String, tier: RarityTier?) -> some View {
        Text(title.uppercased())
            .font(.caption.weight(.bold))
            .foregroundColor(tier?.badgeColor ?? GC.textFaint)
            .kerning(0.4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(GC.bg)
    }

    /// The first `sectionPreviewCount` entries, or every entry once this
    /// group's title has been expanded — keeps a tier section with 14+
    /// cars from turning the whole page into one unbroken scroll.
    private func visibleEntries(for group: (title: String, entries: [MyGameSpotEntry])) -> [MyGameSpotEntry] {
        expandedTiers.contains(group.title) ? group.entries : Array(group.entries.prefix(sectionPreviewCount))
    }

    private func showAllButton(for group: (title: String, entries: [MyGameSpotEntry])) -> some View {
        let isExpanded = expandedTiers.contains(group.title)
        return Button {
            if isExpanded {
                expandedTiers.remove(group.title)
            } else {
                expandedTiers.insert(group.title)
            }
        } label: {
            HStack {
                Text(isExpanded ? "Show less" : "Show all in \(group.title) (\(group.entries.count))")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(GC.textMuted)
                Spacer()
                Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(GC.textFaint)
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - Row

    /// Same left-edge rarity stripe + thumbnail border treatment as
    /// `ActiveGameView.qualifyingSpotRow` (`RarityStripe`) — the tier pill
    /// badge is dropped here since the section header already renders in
    /// the tier's color and the stripe/border repeat the cue per-row.
    private func spotRow(_ entry: MyGameSpotEntry) -> some View {
        Button {
            previewedSpot = spotActivity(for: entry)
        } label: {
            HStack(spacing: 12) {
                thumbnail(entry)

                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.displayTitle)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(GC.textMain)
                        .lineLimit(1)

                    if viewModel.scope == .everyone {
                        Text(entry.spotter.label)
                            .font(.caption)
                            .foregroundColor(GC.textFaint)
                            .lineLimit(1)
                    }
                }

                Spacer()

                Text("+\(entry.pointsCounted)")
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(GC.green)
            }
            .padding(10)
            .padding(.leading, 4)
            .background(GC.bg)
            .overlay(alignment: .leading) { RarityStripe(tier: entry.rarityTier) }
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(GC.orange.opacity(0.3), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    /// Builds a `SpotActivity` from `MyGameSpotEntry`'s own fields, for
    /// `ActivityCarSpotCard`'s detail sheet — same reasoning as
    /// `ActiveGameView.spotActivity(for:)`. `id` must be the spot's real
    /// `activities.id` (via `viewModel.activityIDsBySpot`), not `entry.id`
    /// (a `game_spot_entries.id`) or `entry.spotID` — see that function's
    /// doc comment for why a fabricated id silently breaks comments. This
    /// view has no spotter avatar or location for the spot, so the card
    /// falls back to its own initials badge / omits location for those —
    /// not a crash risk, see `ActivityCarSpotCard`'s own nil-handling.
    private func spotActivity(for entry: MyGameSpotEntry) -> SpotActivity {
        SpotActivity(
            id: viewModel.activityIDsBySpot[entry.spotID] ?? entry.spotID,
            spot: Spot(
                id: entry.spotID, spotterID: entry.userID, make: entry.spot.make, model: entry.spot.model,
                imageURL: entry.spot.imageURL, note: entry.spot.note, spottedAt: entry.createdAt,
                carDefinition: entry.carDefinition.map {
                    SpotCarDefinitionSummary(
                        rarityTier: $0.rarityTier,
                        productionStartYear: $0.productionStartYear,
                        topSpeedMph: $0.topSpeedMph
                    )
                }
            ),
            actorID: entry.userID,
            personName: entry.spotter.label,
            avatarURL: nil,
            timeAgo: timeAgoLabel(entry.createdAt)
        )
    }

    private func timeAgoLabel(_ date: Date) -> String {
        let seconds = max(0, Date().timeIntervalSince(date))
        let minutes = Int(seconds / 60)
        let hours = minutes / 60
        let days = hours / 24
        if days > 0 { return "\(days)d ago" }
        if hours > 0 { return "\(hours)h ago" }
        if minutes > 0 { return "\(minutes)m ago" }
        return "just now"
    }

    private func thumbnail(_ entry: MyGameSpotEntry) -> some View {
        let size: CGFloat = 48
        return ZStack {
            RoundedRectangle(cornerRadius: 9)
                .fill(GC.bg)

            if let urlString = entry.spot.imageURL,
               let url = URL(string: urlString)?.supabaseThumbnail(width: Int(size), height: Int(size)) {
                LazyImage(url: url) { state in
                    if let image = state.image {
                        image.resizable().scaledToFill()
                    } else {
                        Image(systemName: "car.fill")
                            .foregroundColor(GC.textFaint)
                    }
                }
                .processors([ImageProcessors.Resize(size: CGSize(width: size * 2, height: size * 2))])
            } else {
                Image(systemName: "car.fill")
                    .foregroundColor(GC.textFaint)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .stroke(entry.rarityTier?.badgeColor ?? GC.orange.opacity(0.3), lineWidth: entry.rarityTier != nil ? 1.5 : 1)
        )
    }
}

#Preview {
    NavigationStack {
        MySpotsView(gameID: UUID())
    }
}
