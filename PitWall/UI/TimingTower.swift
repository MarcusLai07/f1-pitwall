import SwiftUI

/// The timing tower: one row per car in running order. Click a row to pick the driver for
/// telemetry and the map. The three sectors always show; gap and interval drop out as the panel
/// narrows.
/// Rows glide to their new places when the order changes, a finished lap lights its time up
/// for a moment, and times roll from one value to the next.
struct TimingTower: View {
    let store: PitwallStore

    var body: some View {
        let rows = store.timing.rows
        let kind = store.timing.kind
        let part = store.timing.part
        let zones = kind == .qualifying ? TimingModel.qualifyingZones(part: part, drivers: rows.count) : nil

        Panel {
            GeometryReader { geo in
                let cols = Columns(width: geo.size.width)
                if rows.isEmpty {
                    HStack(spacing: 8) {
                        if store.source != .none { PulseDot(color: Theme.amber, size: 6) }
                        Text(store.source == .none ? "No session" : "Waiting for timing data")
                            .font(.f1(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.muted)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    VStack(spacing: 0) {
                        TowerHeader(cols: cols, part: kind == .qualifying ? part : 0, isRace: kind == .race)
                        // Each row in a host of its own, sliding to its new place through Core
                        // Animation when the order changes (see SlidingStack)
                        SlidingRows(
                            rows: rows.map { row in
                                TowerRow(
                                    row: row,
                                    cols: cols,
                                    isRace: kind == .race,
                                    selected: store.selected.contains(row.num),
                                    inDropZone: zones.map { row.position >= $0.dropZone && row.position < $0.knockout } ?? false,
                                    eliminated: zones.map { row.knockedOut || row.position >= $0.knockout } ?? false
                                )
                            },
                            id: \.row.num, rowHeight: 32, inset: 3, scrolls: true, resync: store.resync
                        ) { row in
                            AnyView(
                                row.equatable()
                                    .contentShape(Rectangle())
                                    .onTapGesture { withAnimation(Theme.snappy) { store.toggleSelected(row.row.num) } }
                                    .environment(store.history)
                            )
                        }
                    }
                }
            }
        }
    }
}

/// Which columns fit. Each width is the whole cell, padding and all, so what's counted is what's
/// drawn. The tower is never narrower than `minimum` (the board's split stops there), which holds
/// the driver, both laps, the tyre and all three sectors; gap, then interval, join as it widens.
struct Columns: Equatable {
    /// Each side of the rows
    static let inset: CGFloat = 10
    static let driver: CGFloat = 106, interval: CGFloat = 68, gap: CGFloat = 66, last: CGFloat = 74, best: CGFloat = 74, tyre: CGFloat = 70, sector: CGFloat = 64
    static let tyreLead: CGFloat = 8, sectorLead: CGFloat = 8
    static let minimum = 2 * inset + driver + last + best + tyre + 3 * sector
    var gap = false, interval = false

    init(width: CGFloat) {
        var used = Self.minimum
        func fits(_ px: CGFloat) -> Bool {
            guard width >= used + px else { return false }
            used += px
            return true
        }
        gap = fits(Self.gap)
        interval = gap && fits(Self.interval)
    }
}

private struct TowerHeader: View {
    let cols: Columns
    let part: Int
    let isRace: Bool

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 6) {
                Text("Driver")
                if part > 0 {
                    Text("Q\(part)")
                        .font(.f1(size: 9.5, weight: .black))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 5)
                        .background(Theme.gold, in: RoundedRectangle(cornerRadius: 3))
                }
            }
            .padding(.leading, 4).frame(width: Columns.driver, alignment: .leading)
            if cols.interval { Text("Int").frame(width: Columns.interval, alignment: .trailing) }
            if cols.gap { Text("Gap").frame(width: Columns.gap, alignment: .trailing) }
            Text("Last").frame(width: Columns.last, alignment: .trailing)
            Text("Best").frame(width: Columns.best, alignment: .trailing)
            // Pit stops ride on the tyre cell, top right, in amber: the heading says so the same way
            Text("Tyre")
                .padding(.leading, Columns.tyreLead)
                .frame(width: Columns.tyre, alignment: .leading)
                .overlay(alignment: .topTrailing) {
                    if isRace {
                        Text("Pit").font(.f1(size: 8, weight: .black)).tracking(0.5).foregroundStyle(Theme.amber)
                            .padding(.trailing, 6).offset(y: -4)
                    }
                }
            ForEach(["S1", "S2", "S3"], id: \.self) {
                Text($0).padding(.leading, Columns.sectorLead).frame(width: Columns.sector, alignment: .leading)
            }
            Spacer(minLength: 0)
        }
        .textCase(.uppercase)
        .font(.f1(size: 10, weight: .bold))
        .tracking(1)
        .foregroundStyle(Theme.dim)
        .padding(.horizontal, Columns.inset)
        .frame(height: 30)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
    }
}

private struct TowerRow: View, Equatable {
    let row: DriverRow
    let cols: Columns
    let isRace: Bool
    let selected: Bool
    let inDropZone: Bool
    let eliminated: Bool

    @State private var hover = false

    static func == (a: Self, b: Self) -> Bool {
        a.row == b.row && a.cols == b.cols && a.isRace == b.isRace && a.selected == b.selected
            && a.inDropZone == b.inDropZone && a.eliminated == b.eliminated
    }

    var body: some View {
        HStack(spacing: 0) {
            driverCell.frame(width: Columns.driver, alignment: .leading)

            if cols.interval {
                intervalCell.frame(width: Columns.interval, alignment: .trailing)
            }
            if cols.gap {
                if row.position == 1 && isRace {
                    Text("LEADER").font(.f1(size: 10, weight: .bold)).tracking(0.8).foregroundStyle(Theme.dim)
                        .padding(.trailing, 8).frame(width: Columns.gap, alignment: .trailing)
                } else {
                    timeText(row.gap, color: Theme.muted).frame(width: Columns.gap, alignment: .trailing)
                }
            }
            timeText(row.lastLap.value, color: cellColor(row.lastLap, plain: Theme.text), weight: .bold, rolls: true)
                // A finished lap lights the time up for a moment
                .frame(width: Columns.last, alignment: .trailing)
            timeText(row.bestLap.value, color: row.bestLap.ob ? Theme.purple : Theme.muted, rolls: true)
                .frame(width: Columns.best, alignment: .trailing)
            TyreHistoryButton(row: row) {
                tyre
                    .padding(.leading, Columns.tyreLead)
                    .frame(width: Columns.tyre, height: 28, alignment: .leading)
                    .overlay(alignment: .topTrailing) { pitStops }
            }
            ForEach(0..<3, id: \.self) { i in
                sector(row.sectors[i]).padding(.leading, Columns.sectorLead).frame(width: Columns.sector, alignment: .leading)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Columns.inset)
        .frame(height: 32)
        // A finished lap lights the time up for a moment (Core Animation)
        .background(alignment: .leading) {
            Flash(color: cellColor(row.lastLap, plain: .white), count: row.laps, cornerRadius: 5, duration: 1.4)
                .frame(width: Columns.last - 6, height: 24)
                .offset(x: lastLapX + 4)
        }
        .background { background }
        .overlay(alignment: .bottom) {
            if !selected { Rectangle().fill(Theme.line.opacity(0.6)).frame(height: 1).padding(.horizontal, 10) }
        }
        .opacity(row.status == .out ? 0.45 : eliminated ? 0.6 : 1)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.12), value: hover)
    }

    /// Where the last lap column starts
    private var lastLapX: CGFloat {
        Columns.inset + Columns.driver + (cols.interval ? Columns.interval : 0) + (cols.gap ? Columns.gap : 0)
    }

    @ViewBuilder private var background: some View {
        if selected {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: row.colorHex).opacity(0.22), Color(hex: row.colorHex).opacity(0.05)], startPoint: .leading, endPoint: .trailing))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.white.opacity(0.55), lineWidth: 1))
                .padding(.horizontal, 4).padding(.vertical, 1)
                .transition(.opacity)
        } else if inDropZone {
            Theme.danger.opacity(0.08)
        } else if hover {
            Theme.hover
        }
    }

    /// Position box, team badge, places gained
    private var driverCell: some View {
        HStack(spacing: 6) {
            // Rolls through Core Animation: a SwiftUI roll redraws the text every frame
            RollingText(text: "\(row.position)", size: 12.5, weight: .black, color: positionInk, alignment: .center)
                .frame(width: 24, height: 22)
                .background(positionFill, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            Text(row.tla)
                .font(.f1(size: 13, weight: .bold))
                .tracking(0.4)
                .foregroundStyle(Theme.isLight(row.colorHex) ? .black : .white)
                .frame(width: 46, height: 22)
                .background(
                    LinearGradient(colors: [Color(hex: row.colorHex), Color(hex: row.colorHex).opacity(0.78)], startPoint: .top, endPoint: .bottom),
                    in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                )
                .saturation(eliminated ? 0.3 : 1)
            if isRace, let grid = row.grid, grid > 0, row.status == .run {
                let gained = grid - row.position
                if gained != 0 {
                    HStack(spacing: 1) {
                        Image(systemName: gained > 0 ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill").font(.system(size: 6))
                        Text("\(abs(gained))").font(.f1(size: 10, weight: .bold))
                    }
                    .foregroundStyle(gained > 0 ? Theme.green : Theme.danger)
                    .help("Started P\(grid)")
                    .transition(.opacity)
                }
            }
        }
    }

    private var positionFill: Color {
        switch row.position {
        case 1: Theme.gold
        case 2: Color(hex: "d4d4d8")
        case 3: Color(hex: "d97706")
        default: Theme.secondary
        }
    }

    private var positionInk: Color {
        row.position <= 3 ? .black : eliminated ? Theme.dim : .white
    }

    /// In the pit or out of the session, the interval column says so instead
    @ViewBuilder private var intervalCell: some View {
        switch row.status {
        case .pit, .pitOut, .out, .stopped:
            Text(statusLabel)
                .font(.f1(size: 10, weight: .black))
                .tracking(0.5)
                .foregroundStyle(row.status == .pit ? .black : Theme.text)
                .padding(.horizontal, 6)
                .frame(height: 18)
                .background(row.status == .pit ? Theme.amber : row.status == .pitOut ? Theme.secondary : Theme.danger.opacity(0.75),
                            in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                .padding(.trailing, 8)
                .transition(.scale(scale: 0.7).combined(with: .opacity))
        case .knockedOut, .run:
            timeText(row.interval, color: row.catching ? Theme.green : Theme.text)
        }
    }

    private var statusLabel: String {
        switch row.status {
        case .pit: "IN PIT"
        case .pitOut: "OUT LAP"
        case .out: "OUT"
        case .stopped: "STOP"
        case .knockedOut, .run: ""
        }
    }

    private func cellColor(_ c: TimeCell, plain: Color) -> Color {
        c.ob ? Theme.purple : c.pb ? Theme.green : plain
    }

    /// Lap times roll up to their new value, with Core Animation doing the roll (see RollingText).
    /// Gaps change every second or two for every car, so they just change.
    @ViewBuilder private func timeText(_ s: String, color: Color, weight: Font.Weight = .semibold, rolls: Bool = false) -> some View {
        if rolls {
            RollingText(text: s, size: 13, weight: weight, color: color)
                .padding(.trailing, 8)
        } else {
            Text(s)
                .font(.timing(13, weight: weight))
                .foregroundStyle(color)
                .lineLimit(1)
                .padding(.trailing, 8)
        }
    }

    @ViewBuilder private var tyre: some View {
        if let t = row.tyre {
            HStack(spacing: 6) {
                TowerTyre(compound: t.compound, size: 20)
                .frame(width: 20, height: 20)
                .opacity(t.isNew ? 1 : 0.7)
                .id(t.compound)
                .transition(.scale(scale: 0.5).combined(with: .opacity))
                // Goes up every lap for every car, so it just changes
                Text("\(t.age)")
                    .font(.timing(12))
                    .foregroundStyle(Theme.muted)
            }
            .animation(Theme.roll, value: t.compound)
        }
    }

    private func sector(_ s: SectorCell) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(s.cell.value)
                .font(.timing(12, weight: .semibold))
                .foregroundStyle(cellColor(s.cell, plain: Theme.yellow))
                .frame(height: 14)
            HStack(spacing: 2) {
                ForEach(Array(s.segments.enumerated()), id: \.offset) { _, status in
                    Capsule().fill(Theme.segment(status)).frame(height: 3)
                }
            }
            .frame(width: Columns.sector - Columns.sectorLead - 6)
        }
    }

    /// A race's pit stops, small and amber at the tyre cell's top right
    @ViewBuilder private var pitStops: some View {
        ZStack {
            if isRace && row.pitStops > 0 {
                Text("\(row.pitStops)")
                    .font(.f1(size: 9, weight: .black))
                    .foregroundStyle(Theme.amber)
                    .padding(.horizontal, 3.5)
                    .frame(minWidth: 13, minHeight: 12)
                    .background(Theme.amber.opacity(0.16), in: Capsule())
                    .help(row.pitStops == 1 ? "1 pit stop" : "\(row.pitStops) pit stops")
                    .id(row.pitStops)
                    .transition(.scale(scale: 0.5).combined(with: .opacity))
            }
        }
        .padding(.trailing, 2)
        .animation(Theme.roll, value: row.pitStops)
    }
}

/// A tyre as the extension draws it: filled in the compound's colour, letter in the middle
private struct TowerTyre: View {
    let compound: String
    var size: CGFloat = 20

    var body: some View {
        let color = Theme.tyre(compound)
        let light = compound == "MEDIUM" || compound == "HARD"
        Text(Theme.tyreShort(compound))
            .font(.f1(size: size * 0.48, weight: .black))
            .foregroundStyle(light ? Color.black : .white)
            .frame(width: size, height: size)
            .background(Circle().fill(LinearGradient(colors: [color, color.opacity(0.8)], startPoint: .top, endPoint: .bottom)))
            .overlay(Circle().strokeBorder(Color.black.opacity(0.35), lineWidth: 1))
    }
}
