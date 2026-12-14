import SwiftUI

// Comparing drivers in the telemetry panel: the picks bar over the cards (each pick with a ×, and
// Reset back to the leader alone), and between two cards how far apart they are now and what the
// last lap did to it.

/// Two cars next to each other in the comparison, the one ahead first
struct PairGap: Equatable {
    /// Now, the car behind to the one ahead: "4.216", or "+1 lap"
    var gap: String?
    /// The car behind's last lap minus the one ahead's, in seconds: over 0 it lost time
    var lastLap: Double?
    /// In a race the last lap says whether the gap is closing; elsewhere it's just a difference
    var isRace: Bool

    init(gap: String?, lastLap: Double?, isRace: Bool) {
        self.gap = gap
        self.lastLap = lastLap
        self.isRace = isRace
    }

    /// From the intervals of every car from the one ahead (not counted) to the one behind: in a race
    /// a car's interval is to the car ahead on the road, elsewhere to the next best lap. Falls back
    /// to the difference of their gaps to the leader where an interval is missing.
    init(ahead: DriverRow, behind: DriverRow, rows: [DriverRow], isRace: Bool) {
        self.isRace = isRace
        let between = rows.filter { $0.position > ahead.position && $0.position <= behind.position }
        var seconds = 0.0, laps = 0
        var complete = !between.isEmpty
        for row in between {
            guard let part = Self.interval(row.interval) else { complete = false; break }
            seconds += part.seconds
            laps += part.laps
        }
        if complete {
            gap = laps > 0 ? (laps == 1 ? "+1 lap" : "+\(laps) laps") : String(format: "%.3f", seconds)
        } else if let a = Self.interval(ahead.gap) ?? (ahead.position == 1 ? (0, 0) : nil), let b = Self.interval(behind.gap) {
            let l = b.laps - a.laps
            gap = l > 0 ? (l == 1 ? "+1 lap" : "+\(l) laps") : l == 0 ? String(format: "%.3f", max(0, b.seconds - a.seconds)) : nil
        }
        if let a = F1Time.lapSeconds(ahead.lastLap.value), let b = F1Time.lapSeconds(behind.lastLap.value) {
            lastLap = b - a
        }
    }

    /// "+0.374" → 0.374 s; "1L", "+2 LAPS" → laps; "" or "LAP 54" → nil
    static func interval(_ s: String) -> (seconds: Double, laps: Int)? {
        let t = s.trimmingCharacters(in: .whitespaces).uppercased()
        if t.isEmpty || t.hasPrefix("LAP") { return nil }
        if t.contains("L") {
            let digits = t.filter(\.isNumber)
            return Int(digits).map { (0, $0) }
        }
        return F1Time.lapSeconds(t).map { ($0, 0) }
    }
}

/// A gap strip that follows the timing: the one view in the panel that reads it, so it alone redraws
/// as the gaps change
struct LiveGapStrip: View {
    let store: PitwallStore
    let ahead: String
    let behind: String
    let vertical: Bool

    var body: some View {
        let rows = store.timing.rows
        if let a = rows.first(where: { $0.num == ahead }), let b = rows.first(where: { $0.num == behind }) {
            GapStrip(pair: PairGap(ahead: a, behind: b, rows: rows, isRace: store.timing.kind == .race), vertical: vertical)
                .equatable()
        } else {
            GapStrip(pair: PairGap(gap: nil, lastLap: nil, isRace: false), vertical: vertical)
        }
    }
}

/// Between two cards: the gap now and the last lap's difference. In a column of cards it's a row
/// under the card ahead; with the cards side by side, a narrow column between them.
struct GapStrip: View, Equatable {
    let pair: PairGap
    let vertical: Bool
    static let height: CGFloat = 30
    static let width: CGFloat = 72

    var body: some View {
        let parts = Group {
            if let gap = pair.gap {
                item("Gap", gap, Theme.text)
                    .help(pair.isRace ? "How far the car behind is from the one ahead now" : "The car behind's best lap against the one ahead's")
            }
            if let d = pair.lastLap {
                item("Last lap", Self.signed(d), tone(d))
                    .help(pair.isRace ? "The car behind's last lap against the one ahead's: \(Self.trend(d))" : "The car behind's last lap against the one ahead's")
            }
        }
        Group {
            if vertical {
                HStack(spacing: 6) {
                    parts
                    if pair.isRace, let d = pair.lastLap, abs(d) >= 0.05 {
                        Label(Self.trend(d), systemImage: d > 0 ? "arrow.up" : "arrow.down")
                            .labelStyle(TrendLabelStyle())
                            .foregroundStyle(tone(d))
                    }
                    Spacer(minLength: 0)
                }
                .padding(.leading, 18)
                .frame(height: Self.height)
                // A thread from card to card
                .background(alignment: .leading) { Rectangle().fill(Theme.border).frame(width: 2).padding(.leading, 8) }
            } else {
                VStack(spacing: 6) {
                    parts
                    if pair.isRace, let d = pair.lastLap, abs(d) >= 0.05 {
                        Image(systemName: d > 0 ? "arrow.up" : "arrow.down")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(tone(d))
                            .help(Self.trend(d).capitalized(with: nil))
                    }
                }
                .frame(width: Self.width)
                .frame(maxHeight: .infinity)
                .background { Rectangle().fill(Theme.border).frame(height: 2).padding(.horizontal, 4) }
            }
        }
        .lineLimit(1)
    }

    /// A row in a column of cards (label beside the value), a small block between cards side by side
    /// (label over the value, to fit the narrow column)
    @ViewBuilder private func item(_ label: String, _ value: String, _ color: Color) -> some View {
        let caption = Text(label.uppercased()).font(.caps(8.5)).tracking(0.7).foregroundStyle(Theme.dim)
        let number = Text(value).font(.timing(12, weight: .bold)).foregroundStyle(color)
        Group {
            if vertical {
                HStack(alignment: .firstTextBaseline, spacing: 4) { caption; number }
                    .padding(.horizontal, 7)
                    .frame(height: 22)
                    .fixedSize()
            } else {
                VStack(spacing: 2) { caption; number }
                    .padding(.vertical, 5)
                    .frame(width: Self.width - 8)
            }
        }
        .background(Theme.secondary, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
    }

    private func tone(_ d: Double) -> Color {
        abs(d) < 0.05 ? Theme.muted : d > 0 ? Color(hex: "f87171") : Color(hex: "4ade80")
    }

    /// 1.355 → "+1.355", -3.348 → "−3.348"
    static func signed(_ d: Double) -> String {
        (d < 0 ? "−" : "+") + String(format: "%.3f", abs(d))
    }

    /// The car behind lost time (the one ahead pulls away) or found some (it closes)
    static func trend(_ d: Double) -> String {
        abs(d) < 0.05 ? "level" : d > 0 ? "pulling away" : "closing"
    }
}

private struct TrendLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon.font(.system(size: 9, weight: .bold))
            configuration.title.font(.f1(size: 11, weight: .semibold))
        }
    }
}

/// Over the cards: the drivers picked (in running order, each with a × to drop it) and Reset,
/// back to the leader alone. With nobody picked, how to pick.
struct CompareBar: View {
    let store: PitwallStore
    /// Picked drivers in running order
    let picked: [String]

    var body: some View {
        HStack(spacing: 6) {
            if picked.isEmpty {
                Text("TELEMETRY").font(.caps(9.5)).tracking(0.9).foregroundStyle(Theme.dim)
                Spacer(minLength: 6)
                Text("Pick up to \(PitwallStore.maxSelected) in the tower")
                    .font(.f1(size: 11)).foregroundStyle(Theme.dim)
                    .lineLimit(1)
            } else {
                ForEach(picked, id: \.self) { num in
                    let d = store.driver(num)
                    Button { withAnimation(Theme.snappy) { store.toggleSelected(num) } } label: {
                        HStack(spacing: 4) {
                            DriverBadge(tla: d?.tla ?? num, colorHex: d?.colorHex ?? "808080", size: 11)
                            Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.dim)
                        }
                    }
                    .buttonStyle(CompareChipStyle())
                    .help("Stop comparing \(d?.tla ?? num)")
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
                }
                Spacer(minLength: 6)
                Button { withAnimation(Theme.snappy) { store.clearSelected() } } label: {
                    ViewThatFits(in: .horizontal) {
                        Label("Reset", systemImage: "arrow.counterclockwise")
                        Image(systemName: "arrow.counterclockwise")
                    }
                    .font(.f1(size: 11, weight: .semibold))
                }
                .buttonStyle(CompareChipStyle())
                .help("Back to the leader alone")
            }
        }
        .frame(height: 24)
    }
}

private struct CompareChipStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Hoverable(configuration, pressed: 0.95) { hover in
            configuration.label
                .foregroundStyle(hover ? Theme.text : Color(hex: "d4d4d8"))
                .padding(.horizontal, 6)
                .frame(height: 22)
                .background(hover ? Color(hex: "2a2a2f") : Theme.secondary, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
        }
    }
}
