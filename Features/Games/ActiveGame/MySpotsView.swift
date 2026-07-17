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
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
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
    }

    // MARK: - Empty state

    private var emptyState: some View {
        VStack(spacing: 14) {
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

    private var content: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                scopePicker
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 4)
                    .background(GC.bg)

                ForEach(viewModel.groupedByRarity, id: \.title) { group in
                    Section {
                        ForEach(group.entries) { entry in
                            spotRow(entry)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 6)
                        }
                    } header: {
                        sectionHeader(group.title)
                    }
                }

                // Bottom loader row — the ONLY paging trigger for the
                // "Everyone" scope, same pattern as `HomeView.feed`'s. Its
                // `.onAppear` fires solely because it's the last lazy child
                // of the LazyVStack, so it materializes on scroll, not on
                // load. `viewModel.hasMorePages` is always `false` for
                // `.mine` (fetched in full up front), so this never shows there.
                if viewModel.hasMorePages {
                    Button {
                        Task { await viewModel.loadMore() }
                    } label: {
                        HStack {
                            Spacer()
                            if viewModel.isLoadingMore {
                                AppSpinner(size: 24)
                            } else {
                                Image(systemName: "chevron.compact.down")
                                    .font(.system(size: 20, weight: .semibold))
                                    .foregroundColor(GC.textFaint)
                            }
                            Spacer()
                        }
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(viewModel.isLoadingMore)
                    .onAppear { Task { await viewModel.loadMore() } }
                }

                Spacer(minLength: 24)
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

    private func sectionHeader(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.caption.weight(.bold))
            .foregroundColor(GC.textFaint)
            .kerning(0.4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(GC.bg)
    }

    // MARK: - Row

    private func spotRow(_ entry: MyGameSpotEntry) -> some View {
        HStack(spacing: 12) {
            thumbnail(entry)

            VStack(alignment: .leading, spacing: 4) {
                Text(entry.displayTitle)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(GC.textMain)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    if let tier = entry.rarityTier {
                        Text(tier.displayName.uppercased())
                            .font(.caption2.weight(.bold))
                            .foregroundColor(tier.badgeColor)
                            .kerning(0.3)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(tier.badgeColor.opacity(0.16))
                            .clipShape(Capsule())
                    }
                    if viewModel.scope == .everyone {
                        Text(entry.spotter.label)
                            .font(.caption)
                            .foregroundColor(GC.textFaint)
                            .lineLimit(1)
                    }
                }
            }

            Spacer()

            Text("+\(entry.pointsCounted)")
                .font(.subheadline.weight(.bold))
                .foregroundColor(GC.green)
        }
        .padding(10)
        .background(GC.raised)
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(GC.border, lineWidth: 1))
    }

    private func thumbnail(_ entry: MyGameSpotEntry) -> some View {
        let size: CGFloat = 48
        return ZStack {
            RoundedRectangle(cornerRadius: 9)
                .fill(GC.surface)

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
                .animation(.easeInOut(duration: 0.2))
            } else {
                Image(systemName: "car.fill")
                    .foregroundColor(GC.textFaint)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 9))
    }
}

#Preview {
    NavigationStack {
        MySpotsView(gameID: UUID())
    }
}
