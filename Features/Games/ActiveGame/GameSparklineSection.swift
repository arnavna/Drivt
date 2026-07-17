import SwiftUI
import Charts

/// Points-over-time visualization for the progress card — a thin,
/// tappable stepped sparkline of the current user's own trajectory,
/// expanding (~300ms ease-out) into a full multi-participant step chart.
/// Points accrue in discrete events (a spot either qualifies for N points
/// or it doesn't — nothing drifts continuously between them), so every
/// line here uses `.interpolationMethod(.stepEnd)` rather than a smoothed
/// curve: flat, sharp jump, flat, jump, matching how the data actually
/// behaves. First real use of Swift Charts in this app.
struct GameSparklineSection: View {
    let game: Game
    let currentUserID: UUID?
    let leaderboard: [GameLeaderboardEntry]
    /// See `ActiveGameViewModel.pointsHistory` — fetched fresh, not part of
    /// the offline snapshot.
    let history: [GamePointsHistoryEntry]
    /// Invoked with the specific entry a tapped step/dot corresponds to —
    /// the caller resolves it to a detail sheet the same way
    /// `ActiveGameView.qualifyingSpotRow` already does (via
    /// `activityIDsBySpot`).
    let onTapEntry: (GamePointsHistoryEntry) -> Void

    @State private var isExpanded = false
    /// Drives the expanded chart's one-time "sprouting up" reveal — every
    /// line's y-values scale from 0 up to their real height over ~0.9s
    /// whenever the chart opens, rather than popping in fully-formed.
    /// Swift Charts animates data changes made under `withAnimation` on its
    /// own, so scaling the plotted values by this and animating it is
    /// enough — no manual per-frame drawing needed.
    @State private var growProgress: Double = 0

    /// Fewer than 3 of the current user's own qualifying spots → the line
    /// would be too sparse to read as a trajectory. Reuses
    /// `GameLeaderboardEntry.qualifyingSpotCount` (already computed
    /// server-side) rather than recounting `history` client-side.
    private var myQualifyingSpotCount: Int {
        guard let currentUserID else { return 0 }
        return leaderboard.first { $0.userID == currentUserID }?.qualifyingSpotCount ?? 0
    }

    private var leaderID: UUID? {
        leaderboard.max { $0.totalPoints < $1.totalPoints }?.userID
    }

    var body: some View {
        if myQualifyingSpotCount < 3 {
            Text("Keep spotting to build your race line")
                .font(.caption)
                .foregroundColor(GC.textFaint)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .center)
        } else {
            VStack(spacing: 0) {
                if isExpanded {
                    expandedChart
                        .frame(height: 180)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                } else {
                    collapsedChart
                        .frame(height: 44)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(.easeOut(duration: 0.3)) { isExpanded.toggle() }
                if isExpanded {
                    growProgress = 0
                    withAnimation(.easeOut(duration: 0.9)) { growProgress = 1 }
                }
            }
        }
    }

    // MARK: - Collapsed: current user only

    private var collapsedChart: some View {
        Chart(trajectory(forUser: currentUserID, scale: 1)) { point in
            LineMark(x: .value("Time", point.date), y: .value("Points", point.cumulative))
                .interpolationMethod(.stepEnd)
                .foregroundStyle(GC.orange)
                .lineStyle(StrokeStyle(lineWidth: 2))
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartLegend(.hidden)
    }

    // MARK: - Expanded: every participant

    /// The leader's line renders full-color and slightly thicker; every
    /// other participant shares one flat, low-opacity muted tone rather
    /// than a distinct hue each — with 8-10 people in a game that keeps the
    /// non-leader traces reading as a quiet backdrop instead of a rainbow
    /// tangle. No text legend/names — a small avatar at the current end of
    /// each line identifies whose trace is whose instead (see
    /// `avatarMarkers`).
    private var expandedChart: some View {
        let participantIDs = Array(Set(history.map(\.userID)))
        // Leader drawn last so its line sits on top of the muted ones.
        let orderedIDs = participantIDs.sorted { ($0 == leaderID ? 1 : 0) < ($1 == leaderID ? 1 : 0) }

        return Chart {
            ForEach(orderedIDs, id: \.self) { userID in
                let isLeader = userID == leaderID
                ForEach(trajectory(forUser: userID, scale: growProgress)) { point in
                    LineMark(
                        x: .value("Time", point.date),
                        y: .value("Points", point.cumulative),
                        series: .value("Player", userID.uuidString)
                    )
                    .interpolationMethod(.stepEnd)
                    .foregroundStyle(isLeader ? GC.orange : GC.textFaint.opacity(0.45))
                    .lineStyle(StrokeStyle(lineWidth: isLeader ? 2.5 : 1.25))
                }
            }
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartLegend(.hidden)
        .chartOverlay { proxy in
            GeometryReader { geometry in
                ZStack {
                    avatarMarkers(proxy: proxy, geometry: geometry, orderedIDs: orderedIDs)
                        .allowsHitTesting(false)

                    Rectangle()
                        .fill(.clear)
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onEnded { value in
                                    let origin = geometry[proxy.plotAreaFrame].origin
                                    let x = value.location.x - origin.x
                                    guard let date: Date = proxy.value(atX: x) else { return }
                                    if let nearest = history.min(by: {
                                        abs($0.createdAt.timeIntervalSince(date)) < abs($1.createdAt.timeIntervalSince(date))
                                    }) {
                                        onTapEntry(nearest)
                                    }
                                }
                        )
                }
            }
        }
        .onAppear {
            // Covers the case where the sparkline is already expanded when
            // this view first appears (e.g. restored some other way) —
            // the tap handler above covers the normal open path.
            guard growProgress == 0 else { return }
            withAnimation(.easeOut(duration: 0.9)) { growProgress = 1 }
        }
    }

    /// Small avatar at the most recent point of each participant's line —
    /// stands in for a text legend, per "no names, just profile pictures."
    /// Fades in alongside the line-growth animation rather than snapping.
    @ViewBuilder
    private func avatarMarkers(proxy: ChartProxy, geometry: GeometryProxy, orderedIDs: [UUID]) -> some View {
        let origin = geometry[proxy.plotAreaFrame].origin
        ForEach(orderedIDs, id: \.self) { userID in
            if let last = trajectory(forUser: userID, scale: 1).last,
               let xPos = proxy.position(forX: last.date),
               let yPos = proxy.position(forY: Int(Double(last.cumulative) * growProgress)) {
                let entry = leaderboard.first { $0.userID == userID }
                AvatarView(
                    displayName: entry?.displayName,
                    username: entry?.username,
                    avatarURL: entry?.avatarURL,
                    size: userID == leaderID ? 20 : 14
                )
                .overlay(Circle().stroke(GC.bg, lineWidth: 1.5))
                .opacity(userID == leaderID ? growProgress : growProgress * 0.7)
                .position(x: xPos + origin.x, y: yPos + origin.y)
            }
        }
    }

    // MARK: - Trajectory

    /// Cumulative running sum ordered by time, with a synthetic `(startsAt,
    /// 0)` leading point so the step line reads as flat-at-zero from the
    /// game's start rather than beginning mid-air at the first real event.
    /// `scale` multiplies every cumulative value (0...1) — used to animate
    /// the expanded chart's one-time "sprouting up" reveal; always `1` for
    /// the collapsed strip and for `avatarMarkers`' own real-position math.
    private func trajectory(forUser userID: UUID?, scale: Double) -> [TrajectoryPoint] {
        guard let userID else { return [] }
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
