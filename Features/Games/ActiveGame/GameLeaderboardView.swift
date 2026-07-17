import SwiftUI
import Charts
import UIKit

/// The full, unbounded leaderboard + interactive points-over-time chart —
/// reached via "View full leaderboard" on the active game page's merged
/// progress/leaderboard card. Deliberately its own screen with its own
/// data fetch (`GameLeaderboardViewModel`) and its own distinct charcoal/
/// statistical background, separate from the rest of the game's orange-
/// on-black look.
struct GameLeaderboardView: View {
    @StateObject private var viewModel: GameLeaderboardViewModel

    /// Distinct from `GC.bg` deliberately — this page reads as a dedicated
    /// "stats" surface, not another card on the main game page.
    private let statsBackground = Color(hex: "17171A")

    init(gameID: UUID) {
        _viewModel = StateObject(wrappedValue: GameLeaderboardViewModel(gameID: gameID))
    }

    var body: some View {
        ZStack {
            statsBackground.ignoresSafeArea()

            if !viewModel.hasLoadedOnce {
                AppSpinner(size: 48, message: "Loading leaderboard…")
            } else if let game = viewModel.game {
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 24) {
                        FullLeaderboardChart(
                            game: game,
                            leaderboard: viewModel.leaderboard,
                            history: viewModel.history,
                            hasLoadedOnce: viewModel.hasLoadedOnce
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
        .navigationTitle("Leaderboard")
        .navigationBarTitleDisplayMode(.inline)
        .task { await viewModel.load() }
        .refreshable { await viewModel.load() }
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
    /// 4th+. The current user's own row gets an orange-tinted background/
    /// border so they're easy to spot in a long list.
    private func fullLeaderboardRow(_ entry: GameLeaderboardEntry, rank: Int) -> some View {
        let isMe = entry.userID == viewModel.currentUserID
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
                size: isTopThree ? 36 : 28
            )
            .overlay(
                Circle().stroke(GC.orange.opacity(ringOpacity), lineWidth: isTopThree ? 2 : 0)
            )

            HStack(spacing: 4) {
                Text(entry.displayLabel)
                    .font(isTopThree ? .subheadline.weight(.bold) : .subheadline.weight(.medium))
                    .foregroundColor(GC.textMain)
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
        .background(isMe ? GC.orange.opacity(0.14) : GC.bg)
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(GC.orange.opacity(isMe ? 0.6 : 0.2), lineWidth: isMe ? 1.5 : 1)
        )
    }
}

// MARK: - Chart

/// Every participant's step-line trajectory, both axes visible (time /
/// points), with drag-to-scrub (shows whoever was actually leading at the
/// scrubbed timestamp, recomputed live) and a "Point Animation" replay
/// button. No tap-to-open-spot-detail here — unlike the smaller sparkline
/// this replaces on the main page, the drag gesture is scrubbing-only.
private struct FullLeaderboardChart: View {
    let game: Game
    let leaderboard: [GameLeaderboardEntry]
    let history: [GamePointsHistoryEntry]
    let hasLoadedOnce: Bool

    /// Scales every plotted cumulative value (0...1) — drives both the
    /// one-time entrance ("sprouting up") and the "Point Animation" replay.
    /// Swift Charts animates mark data changes made under `withAnimation`
    /// on its own, so animating this alone is enough for both.
    @State private var growProgress: Double = 0
    @State private var hasTriggeredEntrance = false
    @State private var isPlayingAnimation = false
    @State private var scrubX: CGFloat?
    @State private var scrubLeaderID: UUID?

    private var leaderID: UUID? {
        leaderboard.max { $0.totalPoints < $1.totalPoints }?.userID
    }

    private var orderedIDs: [UUID] {
        // Leader drawn last so its line sits on top of the muted ones.
        Array(Set(history.map(\.userID))).sorted { ($0 == leaderID ? 1 : 0) < ($1 == leaderID ? 1 : 0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Points over time")
                .font(.subheadline.bold())
                .foregroundColor(GC.textMain)

            chart
                .frame(height: 220)
                .padding(.top, 8)

            pointAnimationButton
        }
        .onChange(of: hasLoadedOnce) { _, loaded in
            if loaded { triggerEntrance() }
        }
        .onAppear {
            if hasLoadedOnce { triggerEntrance() }
        }
    }

    private var chart: some View {
        Chart {
            ForEach(orderedIDs, id: \.self) { userID in
                let isLeader = userID == leaderID
                ForEach(trajectory(forUser: userID, scale: growProgress)) { point in
                    LineMark(
                        x: .value("Time", point.date),
                        y: .value("Points", point.cumulative),
                        series: .value("Player", userID.uuidString)
                    )
                    .interpolationMethod(.stepEnd)
                    .foregroundStyle(isLeader ? GC.orange : GC.textFaint.opacity(0.4))
                    .lineStyle(StrokeStyle(lineWidth: isLeader ? 2.5 : 1.25))
                }
            }
        }
        // Subtle "graphical" backdrop — a soft glow behind the plot plus
        // faint gridlines, rather than a bare/flat chart.
        .background(
            RadialGradient(colors: [GC.orange.opacity(0.06), .clear], center: .center, startRadius: 10, endRadius: 240)
        )
        .chartXAxis {
            AxisMarks { _ in
                AxisGridLine().foregroundStyle(GC.orange.opacity(0.08))
                AxisValueLabel().foregroundStyle(GC.textFaint)
            }
        }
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
                                        scrubLeaderID = nil
                                    }
                                }
                        )

                    if let scrubX, let scrubLeaderID,
                       let entry = leaderboard.first(where: { $0.userID == scrubLeaderID }) {
                        AvatarView(
                            displayName: entry.displayName,
                            username: entry.username,
                            avatarURL: entry.avatarURL,
                            size: 56
                        )
                        .overlay(Circle().stroke(GC.orange, lineWidth: 2))
                        .shadow(color: .black.opacity(0.4), radius: 6)
                        .allowsHitTesting(false)
                        .position(x: min(max(scrubX, 30), geometry.size.width - 30), y: 40)
                    }
                }
            }
        }
    }

    private var pointAnimationButton: some View {
        Button {
            replayAnimation()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "play.fill")
                Text("Point Animation")
            }
            .font(.subheadline.weight(.semibold))
            .foregroundColor(GC.orange)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .overlay(Capsule().stroke(GC.orange.opacity(0.4), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(isPlayingAnimation)
    }

    // MARK: - Scrub

    private func updateScrub(at location: CGPoint, proxy: ChartProxy, geometry: GeometryProxy) {
        scrubX = location.x
        let origin = geometry[proxy.plotAreaFrame].origin
        let xInPlot = location.x - origin.x
        guard let date: Date = proxy.value(atX: xInPlot) else { return }
        scrubLeaderID = leaderAtTime(date)
    }

    /// Whoever had the most cumulative points at `date` — recomputed on
    /// every drag position so the popout reflects lead changes over the
    /// course of the game, not just today's final #1.
    private func leaderAtTime(_ date: Date) -> UUID? {
        var best: (userID: UUID, points: Int)?
        for userID in Set(history.map(\.userID)) {
            let points = history
                .filter { $0.userID == userID && $0.createdAt <= date }
                .reduce(0) { $0 + $1.pointsCounted }
            if best == nil || points > best!.points {
                best = (userID, points)
            }
        }
        return best?.userID
    }

    // MARK: - Animation

    /// Plays once, right after data loads — every line grows from 0 up to
    /// its real height together over ~1s.
    private func triggerEntrance() {
        guard !hasTriggeredEntrance else { return }
        hasTriggeredEntrance = true
        growProgress = 0
        withAnimation(.easeOut(duration: 1.0)) {
            growProgress = 1
        }
    }

    /// Replays the whole game as a short animated race — duration scaled to
    /// how long the game has actually run (constant seconds-of-animation
    /// per real day elapsed), clamped to a 3-10s window, linear timing so
    /// the sweep moves at one constant speed rather than easing in/out.
    private func replayAnimation() {
        guard !isPlayingAnimation else { return }
        isPlayingAnimation = true
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        let elapsedDays = max(Date().timeIntervalSince(game.startsAt) / 86400, 0)
        let duration = min(max(elapsedDays * 2, 3), 10)
        growProgress = 0
        withAnimation(.linear(duration: duration)) {
            growProgress = 1
        }
        Task {
            try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
            isPlayingAnimation = false
        }
    }

    // MARK: - Trajectory

    /// Cumulative running sum ordered by time, with a synthetic `(startsAt,
    /// 0)` leading point so the step line reads as flat-at-zero from the
    /// game's start. `scale` multiplies every cumulative value (0...1) —
    /// see `growProgress`.
    private func trajectory(forUser userID: UUID, scale: Double) -> [TrajectoryPoint] {
        var running = 0
        var points = [TrajectoryPoint(date: game.startsAt, cumulative: 0)]
        for entry in history.filter({ $0.userID == userID }).sorted(by: { $0.createdAt < $1.createdAt }) {
            running += entry.pointsCounted
            points.append(TrajectoryPoint(date: entry.createdAt, cumulative: Int(Double(running) * scale)))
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
