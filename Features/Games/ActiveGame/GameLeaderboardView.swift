import SwiftUI
import Charts
import UIKit

/// The full, unbounded leaderboard + interactive points-over-time chart —
/// reached via "View full leaderboard" on the active game page's merged
/// progress/leaderboard card. Same `GC.bg` background as the rest of the
/// game (no separate charcoal surface) — reads as part of the same game,
/// not a different app section.
struct GameLeaderboardView: View {
    @StateObject private var viewModel: GameLeaderboardViewModel
    @Environment(\.dismiss) private var dismiss

    /// `nil` = "use the current user" — set by tapping a full-leaderboard
    /// row (not its avatar, which opens that person's profile instead; see
    /// `fullLeaderboardRow`). Lives here, not on `FullLeaderboardChart`,
    /// since the row that changes it is rendered by this view.
    @State private var selectedUserID: UUID?
    @State private var previewedUserID: UUID?

    private var effectiveSelectedID: UUID? {
        selectedUserID ?? viewModel.currentUserID
    }

    init(gameID: UUID) {
        _viewModel = StateObject(wrappedValue: GameLeaderboardViewModel(gameID: gameID))
    }

    var body: some View {
        ZStack {
            GC.bg.ignoresSafeArea()

            if !viewModel.hasLoadedOnce {
                AppSpinner(size: 48, message: "Loading leaderboard…")
            } else if let game = viewModel.game {
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 24) {
                        headerRow

                        FullLeaderboardChart(
                            game: game,
                            leaderboard: viewModel.leaderboard,
                            history: viewModel.history,
                            hasLoadedOnce: viewModel.hasLoadedOnce,
                            selectedUserID: effectiveSelectedID
                        )
                        fullLeaderboardSection
                    }
                    .padding(16)
                }
            } else if let errorMessage = viewModel.errorMessage {
                Text(errorMessage)
                    .font(.subheadline)
                    .foregroundColor(GC.textMuted)
                    .padding(24)
            }
        }
        // Whole nav bar hidden — see `ActiveGameView`'s matching comment.
        // `headerRow` below is the in-content replacement.
        .toolbar(.hidden, for: .navigationBar)
        .task { await viewModel.load() }
        .refreshable { await viewModel.load() }
        .sheet(item: $previewedUserID) { userID in
            ProfilePreviewView(userID: userID)
        }
    }

    // MARK: - Back button + title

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
            Text("Leaderboard")
                .font(.headline.weight(.bold))
                .foregroundColor(GC.textMain)
            Spacer()
            Color.clear.frame(width: 36, height: 36)
        }
    }

    // MARK: - Full leaderboard list

    private var fullLeaderboardSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("All players")
                .font(.subheadline.bold())
                .foregroundColor(GC.textMain)

            if viewModel.leaderboard.isEmpty {
                Text("No participants yet.")
                    .font(.caption)
                    .foregroundColor(GC.textFaint)
            } else {
                VStack(spacing: 8) {
                    ForEach(Array(viewModel.leaderboard.enumerated()), id: \.element.id) { index, entry in
                        fullLeaderboardRow(entry, rank: index + 1)
                    }
                }
            }
        }
    }

    /// Real rank numbers again (unlike the main page's ring-only podium) —
    /// 1st/2nd/3rd rendered visually heavier (bigger/bolder/orange) than
    /// 4th+. Row background/border now tracks *selection* (defaults to
    /// you) rather than just "is this me" — tapping the avatar still opens
    /// that person's profile (existing `ProfilePreviewView` convention),
    /// but tapping the rest of the row selects their line on the chart,
    /// with a haptic tick. The "You" tag stays independent of selection so
    /// you can always tell which row is actually yours. The selected row's
    /// name gets a slow, soft white glint (`ShineEffect`) as a secondary
    /// "this one" cue.
    private func fullLeaderboardRow(_ entry: GameLeaderboardEntry, rank: Int) -> some View {
        let isMe = entry.userID == viewModel.currentUserID
        let isSelected = entry.userID == effectiveSelectedID
        let isTopThree = rank <= 3
        let ringOpacity: Double = rank == 1 ? 1 : (rank == 2 ? 0.55 : (rank == 3 ? 0.3 : 0))

        return HStack(spacing: 12) {
            Text("\(rank)")
                .font(isTopThree ? .title3.weight(.heavy) : .subheadline.weight(.semibold))
                .foregroundColor(isTopThree ? GC.orange : GC.textFaint)
                .frame(width: 28, alignment: .leading)

            AvatarView(
                displayName: entry.displayName,
                username: entry.username,
                avatarURL: entry.avatarURL,
                size: isTopThree ? 36 : 28,
                onTap: { previewedUserID = entry.userID }
            )
            .overlay(
                Circle().stroke(GC.orange.opacity(ringOpacity), lineWidth: isTopThree ? 2 : 0)
            )

            HStack(spacing: 4) {
                SwiftUI.Group {
                    if isSelected {
                        Text(entry.displayLabel)
                            .font(isTopThree ? .subheadline.weight(.bold) : .subheadline.weight(.medium))
                            .foregroundColor(GC.textMain)
                            .shineEffect(duration: 1.0)
                    } else {
                        Text(entry.displayLabel)
                            .font(isTopThree ? .subheadline.weight(.bold) : .subheadline.weight(.medium))
                            .foregroundColor(GC.textMain)
                    }
                }
                if isMe {
                    Text("You")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(GC.orange)
                }
            }

            Spacer()

            Text("\(entry.totalPoints)")
                .font(isTopThree ? .title3.weight(.bold) : .subheadline.weight(.semibold))
                .foregroundColor(isTopThree ? GC.orange : GC.textMain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, isTopThree ? 12 : 8)
        .background(isSelected ? GC.orange.opacity(0.14) : GC.bg)
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(GC.orange.opacity(isSelected ? 0.6 : 0.2), lineWidth: isSelected ? 1.5 : 1)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            // The avatar's own `.onTapGesture` (inside `AvatarView`) takes
            // priority over this one when a tap actually lands on it —
            // SwiftUI resolves the more specific/innermost recognizer
            // first, so this only fires for taps elsewhere on the row.
            selectedUserID = entry.userID
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }
}

// MARK: - Chart

/// Every participant's step-line trajectory, encased in a glowing bordered
/// box, replayable from t=0 via "Replay Game." No x-axis (time is implied
/// by the animation itself); the y-axis auto-expands with the data.
///
/// Both the one-time entrance and Replay Game are driven by
/// `TimelineView(.animation)`, not by asking Swift Charts to interpolate
/// between two `withAnimation` snapshots — that's what the *previous*
/// version of this file did, and it produced the wrong animation (lines
/// growing upward from flat, since only the *y-values* were being scaled
/// while every point's real timestamp stayed fixed the whole time — the
/// full time range was visible from frame one, just squashed vertically).
/// `TimelineView` re-invokes on every tick, so `trajectory(forUser:upTo:)`
/// is recomputed fresh each time with the *actual* set of points that
/// exist as of the current animated "playhead" timestamp — a genuine
/// left-to-right reveal, with each line's leading tip (and its avatar
/// marker, for the top 3) landing exactly where the playhead is.
private struct FullLeaderboardChart: View {
    let game: Game
    let leaderboard: [GameLeaderboardEntry]
    let history: [GamePointsHistoryEntry]
    let hasLoadedOnce: Bool
    /// `nil` renders every line muted (shouldn't happen in practice — the
    /// parent always resolves this to at least the current user).
    let selectedUserID: UUID?

    @State private var isAnimating = false
    @State private var animationStartWallClock: Date = .now
    @State private var animationDuration: Double = 1.0
    @State private var hasTriggeredEntrance = false
    /// Captured once per animation (entrance or replay) rather than re-read
    /// every tick, so the target end-of-timeline doesn't drift while a
    /// multi-second replay is mid-flight. Also what the *static*, at-rest
    /// chart renders up to — see `chartBox`.
    @State private var snapshotNow: Date = .now

    @State private var scrubX: CGFloat?
    @State private var scrubDate: Date?
    /// Brief highlight on the box's glow + the #1 avatar marker right when
    /// Replay Game finishes — a small "moment" instead of the replay just
    /// stopping. See `startAnimation`.
    @State private var celebrationPulse = false

    private var topThreeIDs: [UUID] { Array(leaderboard.prefix(3).map(\.userID)) }

    private var orderedIDs: [UUID] {
        // Selected line drawn last so it sits visually on top of the rest.
        Array(Set(history.map(\.userID))).sorted { ($0 == selectedUserID ? 1 : 0) < ($1 == selectedUserID ? 1 : 0) }
    }

    /// Fixed by *today's* standings for the whole component's lifetime —
    /// not recomputed per animation frame during Replay Game, which would
    /// add real complexity/jank risk for very little payoff ("make it
    /// smooth, not buggy").
    private func lineColor(for userID: UUID) -> Color {
        if userID == selectedUserID { return GC.orange }
        if let rank = topThreeIDs.firstIndex(of: userID) {
            let opacities: [Double] = [0.6, 0.4, 0.25]
            return GC.orange.opacity(opacities[rank])
        }
        return GC.textFaint.opacity(0.4)
    }

    private func lineWidth(for userID: UUID) -> CGFloat {
        if userID == selectedUserID { return 2.5 }
        return topThreeIDs.contains(userID) ? 1.75 : 1.25
    }

    /// Not #1 by rank — gap to whoever's one rank above them. `nil` when
    /// they're already in first (nothing to show) or not found at all.
    private var gapToNextPlaceText: String? {
        guard let selectedUserID,
              let index = leaderboard.firstIndex(where: { $0.userID == selectedUserID }),
              index > 0 else { return nil }
        let above = leaderboard[index - 1]
        let gap = above.totalPoints - leaderboard[index].totalPoints
        return "\(gap) pts behind \(above.displayLabel)"
    }

    var body: some View {
        VStack(alignment: .center, spacing: 10) {
            Text("Points over time")
                .font(.subheadline.bold())
                .foregroundColor(GC.textMain)
                .frame(maxWidth: .infinity, alignment: .center)

            chartBox

            if let gapToNextPlaceText {
                Text(gapToNextPlaceText)
                    .font(.caption.weight(.medium))
                    .foregroundColor(GC.textMuted)
                    .frame(maxWidth: .infinity, alignment: .center)
            }

            pointAnimationButton
                .frame(maxWidth: .infinity, alignment: .center)
        }
        .frame(maxWidth: .infinity)
        .onChange(of: hasLoadedOnce) { _, loaded in
            if loaded { triggerEntrance() }
        }
        .onAppear {
            snapshotNow = Date()
            if hasLoadedOnce { triggerEntrance() }
        }
    }

    // MARK: - Box + glow

    /// While animating, a `TimelineView` drives frequent recomputation of
    /// exactly where the "playhead" is and re-renders the chart for that
    /// instant; at rest, a single static render (up to `snapshotNow`) is
    /// used instead, so an idle screen isn't spending anything on ticks.
    @ViewBuilder
    private var chartBox: some View {
        if isAnimating {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                let elapsed = context.date.timeIntervalSince(animationStartWallClock)
                let fraction = min(max(elapsed / max(animationDuration, 0.001), 0), 1)
                let totalSpan = max(snapshotNow.timeIntervalSince(game.startsAt), 0)
                let playheadDate = game.startsAt.addingTimeInterval(totalSpan * fraction)
                chartFrame(playheadDate: playheadDate)
            }
        } else {
            chartFrame(playheadDate: snapshotNow)
        }
    }

    private func chartFrame(playheadDate: Date) -> some View {
        chart(playheadDate: playheadDate)
            .frame(height: 220)
            .padding(16)
            .background(GC.bg)
            .clipShape(RoundedRectangle(cornerRadius: 20))
            .overlay(RotatingGlowBorder(color: GC.orange, cornerRadius: 20, isPulsing: celebrationPulse))
    }

    // MARK: - Chart

    private func chart(playheadDate: Date) -> some View {
        Chart {
            ForEach(orderedIDs, id: \.self) { userID in
                ForEach(trajectory(forUser: userID, upTo: playheadDate)) { point in
                    LineMark(
                        x: .value("Time", point.date),
                        y: .value("Points", point.cumulative),
                        series: .value("Player", userID.uuidString)
                    )
                    .interpolationMethod(.stepEnd)
                    .foregroundStyle(lineColor(for: userID))
                    .lineStyle(StrokeStyle(lineWidth: lineWidth(for: userID)))
                }
            }
        }
        // No time labels — "kind of inferred" from the animation itself.
        // The point axis stays, and auto-expands with the data on its own
        // (no fixed domain set here).
        .chartXAxis(.hidden)
        .chartYAxis {
            AxisMarks { _ in
                AxisGridLine().foregroundStyle(GC.orange.opacity(0.08))
                AxisValueLabel().foregroundStyle(GC.textFaint)
            }
        }
        .chartLegend(.hidden)
        .chartOverlay { proxy in
            GeometryReader { geometry in
                ZStack(alignment: .topLeading) {
                    topThreeAvatarMarkers(playheadDate: playheadDate, proxy: proxy, geometry: geometry)
                        .allowsHitTesting(false)

                    Rectangle()
                        .fill(.clear)
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    updateScrub(at: value.location, proxy: proxy, geometry: geometry)
                                }
                                .onEnded { _ in
                                    withAnimation(.easeOut(duration: 0.2)) {
                                        scrubX = nil
                                        scrubDate = nil
                                    }
                                }
                        )

                    scrubPopout(geometry: geometry)
                }
            }
        }
    }

    /// Small avatar riding the current leading tip of each top-3 line,
    /// ranked by ring opacity like the main page's podium (rank 1
    /// brightest). Always visible (not just during Replay Game),
    /// independent of `selectedUserID` — so selecting a non-top-3 player's
    /// line doesn't move or hide these. Non-interactive: these are
    /// reference points, not a second tap target competing with the
    /// full-leaderboard list below. Position comes directly from
    /// `trajectory(...).last`, which is always exactly at `playheadDate` —
    /// that's what makes these glide smoothly along both axes as the
    /// playhead advances, rather than jumping straight to a final spot.
    @ViewBuilder
    private func topThreeAvatarMarkers(playheadDate: Date, proxy: ChartProxy, geometry: GeometryProxy) -> some View {
        let origin = geometry[proxy.plotAreaFrame].origin
        ForEach(Array(topThreeIDs.enumerated()), id: \.element) { index, userID in
            if let last = trajectory(forUser: userID, upTo: playheadDate).last,
               let xPos = proxy.position(forX: last.date),
               let yPos = proxy.position(forY: last.cumulative),
               let entry = leaderboard.first(where: { $0.userID == userID }) {
                let ringOpacity: Double = index == 0 ? 1 : (index == 1 ? 0.55 : 0.3)
                let isFirst = index == 0
                AvatarView(
                    displayName: entry.displayName,
                    username: entry.username,
                    avatarURL: entry.avatarURL,
                    size: 22
                )
                .overlay(
                    Circle().stroke(
                        GC.orange.opacity(isFirst && celebrationPulse ? 1 : ringOpacity),
                        lineWidth: isFirst && celebrationPulse ? 2.5 : 1.5
                    )
                )
                .position(x: xPos + origin.x, y: yPos + origin.y)
            }
        }
    }

    /// Small rectangular popout — avatar on the left half, the *selected*
    /// player's cumulative points at the scrubbed timestamp on the right
    /// half. Always the selected player (not "whoever was leading then") —
    /// this is what lets you scrub through anyone's trajectory, not just
    /// track lead changes. Not tappable: it only exists mid-drag and
    /// disappears the instant you lift your finger, so there's no stable
    /// window to tap into it the way there is with the full-leaderboard
    /// list rows.
    @ViewBuilder
    private func scrubPopout(geometry: GeometryProxy) -> some View {
        if let scrubX, let scrubDate, let selectedUserID,
           let entry = leaderboard.first(where: { $0.userID == selectedUserID }) {
            HStack(spacing: 0) {
                AvatarView(
                    displayName: entry.displayName,
                    username: entry.username,
                    avatarURL: entry.avatarURL,
                    size: 32
                )
                .padding(8)
                Rectangle()
                    .fill(GC.orange.opacity(0.3))
                    .frame(width: 1, height: 26)
                Text("\(cumulativePoints(forUser: selectedUserID, at: scrubDate))")
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(GC.orange)
                    .padding(.horizontal, 12)
            }
            .background(GC.bg)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(GC.orange.opacity(0.5), lineWidth: 1))
            .shadow(color: .black.opacity(0.4), radius: 6)
            .allowsHitTesting(false)
            .position(x: min(max(scrubX, 60), geometry.size.width - 60), y: 34)
        }
    }

    private var pointAnimationButton: some View {
        Button {
            replayAnimation()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "play.fill")
                Text("Replay Game")
            }
            .font(.subheadline.weight(.semibold))
            .foregroundColor(GC.orange)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .overlay(Capsule().stroke(GC.orange.opacity(0.4), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(isAnimating)
    }

    // MARK: - Scrub

    private func updateScrub(at location: CGPoint, proxy: ChartProxy, geometry: GeometryProxy) {
        scrubX = location.x
        let origin = geometry[proxy.plotAreaFrame].origin
        let xInPlot = location.x - origin.x
        guard let date: Date = proxy.value(atX: xInPlot) else { return }
        scrubDate = date
    }

    private func cumulativePoints(forUser userID: UUID, at date: Date) -> Int {
        history.filter { $0.userID == userID && $0.createdAt <= date }.reduce(0) { $0 + $1.pointsCounted }
    }

    // MARK: - Animation

    /// Plays once, right after data loads — the graph draws itself from
    /// t=0 up to now over ~1.1s.
    private func triggerEntrance() {
        guard !hasTriggeredEntrance else { return }
        hasTriggeredEntrance = true
        startAnimation(duration: 1.1, isReplay: false)
    }

    /// Replays the whole game as a short animated race, from t=0 up to
    /// right now — duration scaled to how long the game has actually run
    /// (constant seconds-of-animation per real day elapsed), clamped to a
    /// ~2-10s window so the "speed" the sweep moves at reads consistent
    /// across games of very different lengths (near-instant for a
    /// brand-new game, capped at 10s for a long-running one).
    private func replayAnimation() {
        guard !isAnimating else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        let elapsedDays = max(Date().timeIntervalSince(game.startsAt) / 86400, 0)
        let duration = min(max(elapsedDays * 2, 2), 10)
        startAnimation(duration: duration, isReplay: true)
    }

    /// Shared driver for both the entrance and Replay Game. `chartBox`'s
    /// `TimelineView` is what actually recomputes the chart every tick
    /// while `isAnimating` is true — this just captures the timing window
    /// it reads from (`snapshotNow`/`animationStartWallClock`/
    /// `animationDuration`) and schedules the completion side-effects via
    /// a plain `Task.sleep` timed to match, decoupled from the tick loop
    /// itself (no "mutate state during view render" hazard).
    private func startAnimation(duration: Double, isReplay: Bool) {
        snapshotNow = Date()
        animationDuration = duration
        animationStartWallClock = Date()
        isAnimating = true
        Task {
            try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
            isAnimating = false
            guard isReplay else { return }
            withAnimation(.easeOut(duration: 0.15)) { celebrationPulse = true }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            try? await Task.sleep(nanoseconds: 500_000_000)
            withAnimation(.easeOut(duration: 0.4)) { celebrationPulse = false }
        }
    }

    // MARK: - Trajectory

    /// Cumulative running sum ordered by time, up to and including a
    /// synthetic point exactly *at* `upTo` (`playheadDate`, or
    /// `snapshotNow` at rest) holding the running value flat. This is what
    /// makes every participant's line always reach the same right edge
    /// together, whether or not they've scored recently — a line that
    /// stopped at its last real event (the old behavior) looked broken
    /// next to one that kept going — and it's also exactly what the
    /// leading-edge avatar markers key off, so they always have a real
    /// (x, y) to sit at as the playhead advances.
    private func trajectory(forUser userID: UUID, upTo playheadDate: Date) -> [TrajectoryPoint] {
        var running = 0
        var points = [TrajectoryPoint(date: game.startsAt, cumulative: 0)]
        for entry in history.filter({ $0.userID == userID }).sorted(by: { $0.createdAt < $1.createdAt }) {
            guard entry.createdAt <= playheadDate else { break }
            running += entry.pointsCounted
            points.append(TrajectoryPoint(date: entry.createdAt, cumulative: running))
        }
        if points.last?.date != playheadDate {
            points.append(TrajectoryPoint(date: playheadDate, cumulative: running))
        }
        return points
    }

    private struct TrajectoryPoint: Identifiable {
        let date: Date
        let cumulative: Int
        var id: Date { date }
    }
}

#Preview {
    NavigationStack {
        GameLeaderboardView(gameID: UUID())
    }
}
