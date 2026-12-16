import SwiftUI

// The pre-race brief: four sections you swipe between or pick from the segmented control. An
// overview (weather, what's at stake, the weekend at a glance, the circuit), tyres (Pirelli's
// compounds, any stint limit or the likely strategy, the sets each driver has left), this event's
// rules, and grid penalties with the stewards' decisions. A port of src/drawer/RaceBrief.tsx; the
// data comes from BriefModel.

/// The race brief, for a tab of the board's bottom drawer
struct RaceBriefPanel: View {
    let store: PitwallStore
    /// Inside the drawer, which draws the chrome and the title: just the header row and pages
    let embedded: Bool
    private let model: BriefModel

    init(store: PitwallStore, embedded: Bool = false) {
        self.store = store
        self.embedded = embedded
        model = BriefModel.shared(for: store)
    }

    var body: some View {
        // The board's panel chrome (Theme's Panel), with the title kept whole: the header beside
        // it gives way first
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                if !embedded {
                    Text("RACE BRIEF")
                        .font(.f1(size: 10.5, weight: .bold))
                        .tracking(1.1)
                        .foregroundStyle(Theme.muted)
                        .fixedSize()
                }
                Spacer(minLength: 8)
                BriefHeader(model: model)
                    .layoutPriority(1)
            }
            .padding(.horizontal, 10)
            .frame(height: 36)
            Rectangle().fill(Theme.line).frame(height: 1)
            BriefPages(store: store, model: model)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background { if !embedded { PanelBackground() } }
        .clipShape(RoundedRectangle(cornerRadius: embedded ? 0 : 10, style: .continuous))
        .overlay {
            if !embedded { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.border.opacity(0.9), lineWidth: 1) }
        }
        .onAppear { model.activate(store) }
        .onDisappear { model.deactivate() }
        .onChange(of: store.source) { model.sync(store) }
        .onChange(of: store.session) { model.sync(store) }
    }
}

// MARK: - Look

/// The extension's zinc, amber and orange (Tailwind), beside Theme's
private enum Tone {
    static let text = Color(hex: "f4f4f5")
    static let body = Color(hex: "d4d4d8")
    static let card = Color(hex: "18181b")
    static let chip = Color(hex: "27272a")
    static let amber200 = Color(hex: "fde68a")
    static let amber300 = Color(hex: "fcd34d")
    static let amber400 = Color(hex: "fbbf24")
    static let amber900 = Color(hex: "78350f")
    static let amber950 = Color(hex: "451a03")
    static let orange300 = Color(hex: "fdba74")
    static let orange400 = Color(hex: "fb923c")
    static let orange500 = Color(hex: "f97316")
    static let green400 = Color(hex: "4ade80")
    static let sky300 = Color(hex: "7dd3fc")
    static let red300 = Color(hex: "fca5a5")
    static let red500 = Color(hex: "ef4444")

    static func compound(_ c: String) -> Color {
        switch c {
        case "SOFT": Color(hex: "ef4444")
        case "MEDIUM": Color(hex: "eab308")
        case "HARD": Color(hex: "e5e7eb")
        case "INTERMEDIATE": Color(hex: "22c55e")
        case "WET": Color(hex: "3b82f6")
        default: Theme.dim
        }
    }

    /// A team colour that reads on the dark panel (Cadillac's is near black)
    static func readable(_ hex: String) -> Color {
        let v = UInt32(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0
        let luma = (Double((v >> 16) & 0xff) * 299 + Double((v >> 8) & 0xff) * 587 + Double(v & 0xff) * 114) / 1000
        return luma < 60 ? body : Color(hex: hex)
    }
}

@MainActor
private enum BriefFormat {
    private static func formatter(_ template: String) -> DateFormatter {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate(template)
        return f
    }

    static let day = formatter("EEE d MMM HH:mm")
    static let stamp = formatter("EEE HH:mm")
    static let weekday = formatter("EEE")

    static func date(_ ms: Double, _ f: DateFormatter) -> String { f.string(from: Date(timeIntervalSince1970: ms / 1000)) }

    /// Points, with the odd half point
    static func points(_ p: Double) -> String { p == p.rounded() ? String(Int(p)) : String(format: "%.1f", p) }

    static func plural(_ n: Int, _ one: String, _ many: String? = nil) -> String { "\(n) \(n == 1 ? one : many ?? one + "s")" }
}

/// Pirelli/FIA dry allocation per driver: 13 sets on a normal weekend (8 soft, 3 medium, 2 hard),
/// 12 on a sprint weekend (6 soft, 4 medium, 2 hard). A fixed rule, not in the feed.
private struct Allocation {
    var soft: Int, medium: Int, hard: Int
    var total: Int { soft + medium + hard }
    static func of(sprint: Bool) -> Allocation { sprint ? .init(soft: 6, medium: 4, hard: 2) : .init(soft: 8, medium: 3, hard: 2) }
    var byCompound: [(String, Int)] { [("SOFT", soft), ("MEDIUM", medium), ("HARD", hard)] }
}

/// How many stops a stint limit forces over a race distance, and the earliest laps the first and
/// last of them can fall on
private func capMaths(_ cap: Int, laps: Int?) -> (stops: Int, firstFrom: Int, lastFrom: Int)? {
    guard let laps, laps > cap else { return nil }
    let stops = Int((Double(laps) / Double(cap)).rounded(.up)) - 1
    return (stops, max(1, laps - stops * cap), laps - cap)
}

/// The "rules" tab is worth a look: a stint limit, or notes for this event
private func rulesSpecial(_ e: BriefEvent?) -> Bool { e?.tyres?.stintCap != nil || !(e?.rules.isEmpty ?? true) }

// MARK: - Header and pages

private struct BriefHeader: View {
    let model: BriefModel

    var body: some View {
        // The meeting, its circuit and the race start, dropping the circuit, then the time, then
        // the name as the drawer narrows
        ViewThatFits(in: .horizontal) {
            line(circuit: true, start: true, name: true)
            line(circuit: false, start: true, name: true)
            line(circuit: false, start: false, name: true)
            line(circuit: false, start: false, name: false)
        }
    }

    private func line(circuit: Bool, start: Bool, name: Bool) -> some View {
        HStack(spacing: 10) {
            if let t = model.target {
                if name {
                    Text(t.meeting.name).font(.f1(size: 13, weight: .black)).foregroundStyle(Tone.text)
                }
                if circuit, let c = t.meeting.circuitShortName {
                    Text(c).font(.f1(size: 11)).foregroundStyle(Theme.muted)
                }
                if start, let at = t.race?.start {
                    Text(BriefFormat.day.string(from: at))
                        .font(.timing(11, weight: .regular))
                        .foregroundStyle(Theme.muted)
                        .help("\(t.race?.name ?? "Race") start, your time")
                }
            }
            SegmentPills(selection: Bindable(model).tab, values: BriefTab.allCases, height: 24) { tab in
                label(tab)
            }
            .help(rulesSpecial(model.event) ? "Something unusual in this weekend's rules" : "Race brief sections. Swipe to move between them.")
        }
        .lineLimit(1)
        .fixedSize()
    }

    /// The extension marks the rules tab when something's unusual, and counts grid drops
    @ViewBuilder private func label(_ tab: BriefTab) -> some View {
        switch tab {
        case .rules:
            HStack(spacing: 4) {
                Text(tab.label)
                if rulesSpecial(model.event) { Circle().fill(Tone.amber400).frame(width: 5, height: 5) }
            }
        case .grid:
            HStack(spacing: 4) {
                Text(tab.label)
                if !model.grid.isEmpty {
                    Text("\(model.grid.count)")
                        .font(.f1(size: 9.5, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(minWidth: 15, minHeight: 15)
                        .background(Tone.orange400, in: Capsule())
                }
            }
        default:
            Text(tab.label)
        }
    }
}

/// The sections side by side, a page each: swipe between them, or pick one above
private struct BriefPages: View {
    let store: PitwallStore
    let model: BriefModel
    @State private var shown: BriefTab?
    /// While a pick scrolls across several pages, where it's going
    @State private var heading: BriefTab?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if model.target == nil {
            BriefEmpty(text: model.problem ?? "Waiting for the schedule…")
        } else {
            GeometryReader { geo in
                let wide = geo.size.width >= 600
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 0) {
                        ForEach(BriefTab.allCases) { tab in
                            BriefPage(tab: tab, store: store, model: model, wide: wide)
                                .frame(width: geo.size.width, height: geo.size.height)
                                .id(tab)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.paging)
                .scrollPosition(id: $shown)
                .scrollIndicators(.never)
                .onAppear { shown = model.tab }
                .onChange(of: model.tab) { _, tab in
                    guard shown != tab else { return }
                    if reduceMotion {
                        shown = tab
                    } else {
                        heading = tab
                        withAnimation(.smooth(duration: 0.3)) {
                            shown = tab
                        } completion: {
                            // Landed, or a swipe took over on the way: follow where it ended up
                            heading = nil
                            if let shown, shown != model.tab { model.tab = shown }
                        }
                    }
                }
                .onChange(of: shown) { _, tab in
                    guard let tab else { return }
                    if let heading {
                        if heading == tab { self.heading = nil }
                        return
                    }
                    if tab != model.tab { model.tab = tab }
                }
            }
        }
    }
}

private struct BriefPage: View {
    let tab: BriefTab
    let store: PitwallStore
    let model: BriefModel
    let wide: Bool

    var body: some View {
        switch tab {
        case .overview: OverviewPage(model: model, wide: wide)
        case .tyres: TyresPage(model: model, wide: wide)
        case .rules: RulesPage(model: model)
        case .grid: GridPage(store: store, model: model)
        }
    }
}

/// A section's content, scrolling when it runs long
private struct PageScroll<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView(.vertical) {
            content
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .scrollIndicators(.never)
    }
}

private struct BriefEmpty: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.f1(size: 12.5))
            .foregroundStyle(Theme.muted)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Building blocks

/// A rounded card with a small caps title, amber when it's something unusual for this event
private struct Card<Content: View, Aside: View>: View {
    let title: String
    var special = false
    @ViewBuilder var aside: Aside
    @ViewBuilder var content: Content

    init(_ title: String, special: Bool = false, @ViewBuilder aside: () -> Aside, @ViewBuilder content: () -> Content) {
        self.title = title
        self.special = special
        self.aside = aside()
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(title.uppercased())
                    .font(.f1(size: 9.5, weight: .bold))
                    .tracking(1.3)
                    .foregroundStyle(special ? Tone.amber400 : Theme.muted)
                Spacer(minLength: 0)
                aside
            }
            content
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(CardFill(special: special))
    }
}

/// A brief card's ground: a faint fall of light, a hairline edge lit at the top; amber when special
private struct CardFill: View {
    var special = false
    var radius: CGFloat = 10

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        shape
            .fill(special
                ? LinearGradient(colors: [Tone.amber950.opacity(0.34), Tone.amber950.opacity(0.18)], startPoint: .top, endPoint: .bottom)
                : LinearGradient(colors: [Color.white.opacity(0.035), Color.white.opacity(0.015)], startPoint: .top, endPoint: .bottom))
            .overlay(
                shape.strokeBorder(
                    special
                        ? LinearGradient(colors: [Tone.amber900, Tone.amber900.opacity(0.6)], startPoint: .top, endPoint: .bottom)
                        : LinearGradient(colors: [Color.white.opacity(0.1), Color.white.opacity(0.05)], startPoint: .top, endPoint: .bottom),
                    lineWidth: 1)
            )
    }
}

extension Card where Aside == EmptyView {
    init(_ title: String, special: Bool = false, @ViewBuilder content: () -> Content) {
        self.init(title, special: special, aside: { EmptyView() }, content: content)
    }
}

/// Two cards side by side when there's room (equal heights), else one above the other
private struct Pair<A: View, B: View>: View {
    let wide: Bool
    @ViewBuilder var a: A
    @ViewBuilder var b: B

    var body: some View {
        if wide {
            HStack(alignment: .top, spacing: 8) {
                a
                b
            }
            .fixedSize(horizontal: false, vertical: true)
        } else {
            VStack(spacing: 8) {
                a
                b
            }
        }
    }
}

private struct Note: View {
    let text: Text
    init(_ s: String) { text = Text(s) }
    init(_ t: Text) { text = t }

    var body: some View {
        text
            .font(.f1(size: 10))
            .foregroundStyle(Theme.dim)
            .fixedSize(horizontal: false, vertical: true)
            .tint(Tone.amber300)
    }
}

private struct Message: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.f1(size: 12))
            .foregroundStyle(Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// "Doc 31", opening the FIA's PDF
private struct DocLink: View {
    let doc: BriefDoc
    var label: String?

    var body: some View {
        if let url = URL(string: doc.url) {
            Link(label ?? Self.name(doc), destination: url)
                .foregroundStyle(Tone.amber300.opacity(0.9))
                .pointerStyle(.link)
                .help(doc.title.isEmpty ? "Open the FIA's document" : doc.title)
        }
    }

    static func name(_ doc: BriefDoc) -> String { doc.num.map { "Doc \($0)" } ?? "Doc" }
}

/// Text with a document link at the end ("Car 1 left the track · Doc 62"), as one line that can
/// truncate. Links in Text take the tint.
private func linked(_ text: String, _ doc: BriefDoc?, label: String? = nil) -> AttributedString {
    var s = AttributedString(text)
    if let doc, let url = URL(string: doc.url) {
        s += AttributedString(text.isEmpty ? "" : " · ")
        var link = AttributedString(label ?? DocLink.name(doc))
        link.link = url
        s += link
    }
    return s
}

/// Lays out its children in rows, wrapping when the next doesn't fit
private struct Flow: Layout {
    var spacingX: CGFloat = 20
    var spacingY: CGFloat = 7

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, widest: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width {
                x = 0
                y += row + spacingY
                row = 0
            }
            widest = max(widest, x + size.width)
            x += size.width + spacingX
            row = max(row, size.height)
        }
        return CGSize(width: proposal.width ?? widest, height: y + row)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, row: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += row + spacingY
                row = 0
            }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacingX
            row = max(row, size.height)
        }
    }
}

/// A small coloured label: a rule's tag, a decision's outcome
private struct Chip: View {
    let text: String
    var fill: Color = Tone.chip
    var ink: Color = Tone.body
    var caps = false

    var body: some View {
        Text(caps ? text.uppercased() : text)
            .font(.f1(size: caps ? 9 : 10.5, weight: .bold))
            .tracking(caps ? 1 : 0)
            .foregroundStyle(ink)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(fill, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            .fixedSize()
    }
}

// MARK: - Overview

private struct OverviewPage: View {
    let model: BriefModel
    let wide: Bool

    var body: some View {
        let target = model.target
        PageScroll {
            VStack(spacing: 8) {
                Pair(wide: wide) {
                    WeatherCard(weather: model.weather, past: target?.isPast ?? false)
                } b: {
                    StakeCard(stake: model.stake)
                }
                ThisWeekendCard(model: model)
                CircuitCard(name: target?.meeting.circuitShortName ?? target?.meeting.location ?? "this circuit", circuit: model.circuit)
            }
        }
    }
}

private struct WeatherCard: View {
    let weather: BriefLoad<BriefRaceWeather>
    let past: Bool

    var body: some View {
        Card("Race-day weather") {
            switch weather {
            case .loading:
                Message("Loading forecast…")
            case .missing:
                Message(past ? "No forecast kept for this race." : "Forecast not available yet (more than two weeks out, or no data).")
            case .ready(let w):
                HStack(spacing: 16) {
                    HStack(alignment: .firstTextBaseline, spacing: 1) {
                        Text("\(w.temp)").font(.f1(size: 28, weight: .black)).foregroundStyle(Tone.text)
                            .contentTransition(.numericText(value: Double(w.temp)))
                        Text("°C").font(.f1(size: 14)).foregroundStyle(Theme.muted)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(w.dry ? "Likely dry" : "Rain possible")
                            .font(.f1(size: 12, weight: .bold))
                            .foregroundStyle(w.dry ? Tone.green400 : Tone.sky300)
                        Text("\(w.rain)% rain · \(w.wind) km/h wind")
                            .font(.timing(12, weight: .regular))
                            .foregroundStyle(Theme.muted)
                    }
                }
            }
            Note("Forecast at the circuit around race start · Open-Meteo")
        }
    }
}

private struct StakeCard: View {
    let stake: BriefLoad<BriefStake>

    var body: some View {
        Card("What's at stake") {
            switch stake {
            case .loading:
                Message("Loading standings…")
            case .missing:
                Message("Standings not available right now.")
            case .ready(let s):
                VStack(alignment: .leading, spacing: 4) {
                    if s.firstRound { Message("The season's first round: no standings yet.") }
                    ForEach(s.lines, id: \.what) { line in
                        lineView(line)
                    }
                    Text("\(s.maxThisRound) pts on offer this round\(s.sprint ? " (sprint weekend)" : "").")
                        .font(.f1(size: 10))
                        .foregroundStyle(Theme.dim)
                        .padding(.top, 1)
                }
            }
        }
    }

    @ViewBuilder private func lineView(_ l: BriefTitleLine) -> some View {
        if l.clinched {
            Label {
                Text("\(l.what.prefix(1).uppercased() + l.what.dropFirst()) title already decided.")
            } icon: {
                Image(systemName: "trophy.fill")
            }
            .font(.f1(size: 12))
            .foregroundStyle(Tone.amber300)
        } else {
            let tail = l.clinchable
                ? Text("Can clinch it this weekend.").fontWeight(.semibold).foregroundStyle(Tone.amber300)
                : Text("\(l.stillIn) still in it · \(l.remaining) pts left.").foregroundStyle(Theme.muted)
            Text("\(Text(l.leader).bold().foregroundStyle(Tone.text)) leads the \(l.what) title by \(Text(BriefFormat.points(l.lead)).bold().foregroundStyle(Tone.text)). \(tail)")
                .font(.f1(size: 12))
                .foregroundStyle(Tone.body)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct ThisWeekendCard: View {
    let model: BriefModel

    var body: some View {
        let event = model.event, grid = model.grid
        let cap = event?.tyres?.stintCap
        let maths = cap.flatMap { capMaths($0, laps: model.circuit?.laps) }
        let decisions = event?.stewards.filter { $0.kind != .lapsDeleted && $0.kind != .grid } ?? []
        let count = { (k: BriefStewardKind) in decisions.filter { $0.kind == k }.count }
        let others = [
            count(.penalty) > 0 ? BriefFormat.plural(count(.penalty), "penalty", "penalties") : nil,
            count(.fine) > 0 ? BriefFormat.plural(count(.fine), "fine") : nil,
            count(.reprimand) > 0 ? BriefFormat.plural(count(.reprimand), "reprimand") : nil,
            count(.cleared) > 0 ? "\(count(.cleared)) cleared" : nil,
        ].compactMap { $0 }.joined(separator: " · ")
        let season = model.target?.season ?? 0

        let rules: (title: String, sub: String, hot: Bool) =
            if let cap {
                ("\(cap)-lap cap per set", maths.map { "Forces at least \(BriefFormat.plural($0.stops, "stop"))" } ?? "Max laps on any one set", true)
            } else if let n = event?.rules.count, n > 0 {
                (BriefFormat.plural(n, "note"), "For this event", true)
            } else if event != nil {
                ("Nothing unusual", "Standard \(season) rules", false)
            } else {
                ("Not out yet", "The FIA's notes come in race week", false)
            }
        let gridTile: (title: String, sub: String, hot: Bool) =
            if let first = grid.first {
                ("\(first.code ?? first.car.map { "#\($0)" } ?? "") \(first.penaltyText)",
                 grid.count > 1 ? "+\(grid.count - 1) more grid drop\(grid.count > 2 ? "s" : "")" : (others.isEmpty ? "On Sunday's grid" : others), true)
            } else if event != nil {
                ("No grid drops", others.isEmpty ? "No stewards' decisions yet" : others, false)
            } else {
                ("Nothing yet", model.weekendLoaded ? "Shows once the FIA publishes" : "Loading…", false)
            }

        Card("This weekend") {
            HStack(spacing: 6) {
                Tile(label: "Tyres",
                     title: model.compounds.map { "\($0.hard) · \($0.medium) · \($0.soft)" } ?? "Not announced",
                     sub: model.compounds?.rangeName ?? "Pirelli names them before the race") { model.tab = .tyres }
                Tile(label: "Rules", title: rules.title, sub: rules.sub, tone: rules.hot ? .amber : nil) { model.tab = .rules }
                Tile(label: "Grid & penalties", title: gridTile.title, sub: gridTile.sub, tone: gridTile.hot ? .orange : nil) { model.tab = .grid }
            }
        }
    }
}

private struct Tile: View {
    enum Tint { case amber, orange }
    let label: String
    let title: String
    let sub: String
    var tone: Tint?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 3) {
                    Text(label.uppercased())
                    Image(systemName: "chevron.right").font(.system(size: 7, weight: .heavy))
                }
                .font(.f1(size: 9, weight: .bold))
                .tracking(1)
                .foregroundStyle(tone == .amber ? Tone.amber400 : tone == .orange ? Tone.orange400 : Theme.muted)
                Text(title).font(.f1(size: 12.5, weight: .bold)).foregroundStyle(Tone.text)
                Text(sub).font(.f1(size: 11)).foregroundStyle(Theme.muted)
            }
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(TileStyle(tone: tone))
        .help("Open \(label)")
    }

    /// Lights up under the pointer and gives a little when pressed
    private struct TileStyle: ButtonStyle {
        let tone: Tint?

        func makeBody(configuration: Configuration) -> some View {
            let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
            return Hoverable(configuration, pressed: 0.98, shape: shape) { hover in
                configuration.label
                    .background(
                        shape.fill(tone == .amber ? Tone.amber950.opacity(hover ? 0.5 : 0.35) : Tone.card.opacity(hover ? 1 : 0.75))
                    )
                    .overlay(shape.fill(configuration.isPressed ? Theme.pressed : hover ? Theme.hover : .clear))
                    .overlay(shape.strokeBorder(tone == .amber ? Tone.amber900 : Color.white.opacity(hover ? 0.16 : 0.08), lineWidth: 1))
            }
        }
    }
}

private struct CircuitCard: View {
    let name: String
    let circuit: BriefCircuitFacts?

    var body: some View {
        Card("Circuit guide") {
            if let c = circuit {
                Flow {
                    Fact(label: "Length", value: c.length.map { "\(String(format: "%.3f", $0)) km" })
                    Fact(label: "Turns", value: c.turns.map(String.init))
                    Fact(label: "Laps", value: c.laps.map(String.init))
                    Fact(label: "Distance", value: c.raceDistance.map { "\(Int($0.rounded())) km" })
                    Fact(label: "DRS zones", value: c.drsZones.flatMap { $0 > 0 ? String($0) : nil })
                    Fact(label: "Pit loss", value: c.pitLoss.map { "\(BriefFormat.points($0))s" })
                    Fact(label: "First GP", value: c.firstGP.map(String.init))
                    if let record = c.lapRecord { Fact(label: "Lap record", value: record, sub: c.lapRecordBy) }
                }
            } else {
                Message("No guide for \(name) yet.")
            }
        }
    }
}

private struct Fact: View {
    let label: String
    let value: String?
    var sub: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label.uppercased()).font(.caps(9)).tracking(0.9).foregroundStyle(Theme.muted)
            Text(value ?? "—").font(.timing(13, weight: .bold)).foregroundStyle(Tone.text)
            if let sub { Text(sub).font(.f1(size: 10)).foregroundStyle(Theme.muted) }
        }
        .fixedSize()
    }
}

// MARK: - Tyres

private struct TyresPage: View {
    let model: BriefModel
    let wide: Bool

    var body: some View {
        let target = model.target
        let cap = model.event?.tyres?.stintCap
        PageScroll {
            VStack(spacing: 8) {
                Pair(wide: wide) {
                    CompoundsCard(compounds: model.compounds, rules: model.event?.tyres)
                } b: {
                    if let cap {
                        StintCapCard(cap: cap, laps: model.circuit?.laps, strategy: model.strategy.value)
                    } else {
                        StrategyCard(strategy: model.strategy)
                    }
                }
                TyreSetsCard(sets: model.tyres, sprint: target?.sprint ?? false, wide: wide, source: model.tyreSource)
            }
        }
    }
}

private struct CompoundsCard: View {
    let compounds: BriefCompounds?
    let rules: BriefTyreRules?

    var body: some View {
        Card("Pirelli compounds", aside: {
            if compounds?.source == .fia {
                Text("● FIA")
                    .font(.f1(size: 9, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(Tone.green400)
                    .help("Read from the FIA's copy of Pirelli's prescriptions")
            }
        }) {
            if let c = compounds {
                // A ring in the colour the tyre wears this weekend, its C-number inside
                HStack(spacing: 16) {
                    ForEach([("Hard", c.hard, "HARD"), ("Medium", c.medium, "MEDIUM"), ("Soft", c.soft, "SOFT")], id: \.0) { role, number, key in
                        HStack(spacing: 6) {
                            ZStack {
                                Circle().strokeBorder(Tone.compound(key), lineWidth: 3)
                                Text(number).font(.f1(size: 10, weight: .black)).foregroundStyle(Tone.compound(key))
                            }
                            .frame(width: 28, height: 28)
                            Text(role).font(.f1(size: 11.5)).foregroundStyle(Tone.body)
                        }
                    }
                }
                if let rules, !rules.mandatory.isEmpty {
                    let q3 = rules.q3.map { Text(" · Q3 tyre \(Text($0).bold().foregroundStyle(Tone.text))") } ?? Text("")
                    Text("Mandatory race tyres \(Text(rules.mandatory.joined(separator: " · ")).bold().foregroundStyle(Tone.text))\(q3)")
                        .font(.f1(size: 11))
                        .foregroundStyle(Theme.muted)
                        .help("Sets Pirelli's prescriptions set aside for the race, and for Q3")
                }
                if let rules {
                    let published = rules.doc.published.map { " · " + BriefFormat.date($0, BriefFormat.stamp) } ?? ""
                    Note(Text(linked("", rules.doc, label: "FIA \(DocLink.name(rules.doc)) · Pirelli preview") + AttributedString(published)))
                } else {
                    Note("Pirelli's announcement · the FIA's copy replaces it during race week")
                }
            } else {
                Message("Not announced yet for this race.")
            }
        }
    }
}

private struct StintCapCard: View {
    let cap: Int
    let laps: Int?
    let strategy: BriefRaceStrategy?

    var body: some View {
        let maths = capMaths(cap, laps: laps)
        Card("Tyre life cap", special: true, aside: {
            Text("THIS EVENT").font(.f1(size: 9, weight: .bold)).tracking(0.8).foregroundStyle(Tone.amber400)
        }) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(cap) laps").font(.f1(size: 22, weight: .black)).foregroundStyle(Tone.amber300)
                Text("max per set, all sessions").font(.f1(size: 11)).foregroundStyle(Tone.body)
            }
            if let maths, let laps {
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(Text("Forced \(maths.stops)-stop:").bold()) \(laps) laps needs \(maths.stops + 1) stints.")
                        .font(.f1(size: 11.5))
                        .foregroundStyle(Tone.text)
                    Text("First stop no earlier than lap \(maths.firstFrom) · last stop no earlier than lap \(maths.lastFrom).")
                        .font(.f1(size: 11))
                        .foregroundStyle(Theme.muted)
                }
            }
            if let s = strategy {
                Note("\(String(s.season)): \(s.summary)\(s.pitSeconds.map { " · ~\($0)s / stop" } ?? "")")
            }
        }
    }
}

private struct StrategyCard: View {
    let strategy: BriefLoad<BriefRaceStrategy>

    var body: some View {
        Card("Likely strategy") {
            switch strategy {
            case .loading:
                Message("Reading past races…")
            case .missing:
                Message("No pit-stop history for this circuit yet.")
            case .ready(let s):
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("Typically a \(s.typical)-stop race").font(.f1(size: 13, weight: .bold)).foregroundStyle(Tone.text)
                        if let pit = s.pitSeconds {
                            Text("~\(pit)s / stop")
                                .font(.timing(12, weight: .bold))
                                .foregroundStyle(Tone.amber300)
                                .help("Median pit-lane time lost per stop in the last race here")
                        }
                    }
                    Text("\(String(s.season)): \(s.summary)").font(.f1(size: 11)).foregroundStyle(Theme.muted)
                    Note("From the last race here · Jolpica").padding(.top, 3)
                }
            }
        }
    }
}

private struct TyreSetsCard: View {
    let sets: BriefTyreSets?
    let sprint: Bool
    let wide: Bool
    let source: String

    var body: some View {
        let alloc = Allocation.of(sprint: sprint)
        let weekend = sets?.weekend ?? false
        Card(weekend ? "Tyre sets left (this weekend)" : "Tyre sets used (this session)") {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("WEEKEND ALLOCATION").font(.f1(size: 9.5)).tracking(1).foregroundStyle(Theme.muted)
                ForEach(alloc.byCompound, id: \.0) { compound, n in
                    Text("\(n)\(Theme.tyreShort(compound))").font(.timing(11, weight: .bold)).foregroundStyle(Tone.compound(compound))
                }
                Text("\(alloc.total) sets\(sprint ? " · sprint" : "")").font(.timing(11, weight: .semibold)).foregroundStyle(Tone.body)
            }
            .help("Each driver's dry allocation for the weekend.")

            if let sets {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16, alignment: .leading), count: wide ? 4 : 2), alignment: .leading, spacing: 3) {
                    ForEach(sets.rows) { row in
                        TyreSetRow(row: row, alloc: alloc, weekend: weekend)
                    }
                }
                Note(weekend
                    ? "Sets left = allocation − new sets run across the weekend's sessions\(sets.skipped > 0 ? " (\(sets.skipped) \(sets.source) wouldn't send, so these read a little high)" : ""). Excludes mandatory practice returns, so treat it as a close estimate."
                    : "Standard dry allocation · the feed reports only the current session's sets, so this is used-so-far, not the whole weekend.")
            } else {
                Message("Shows during a session, once cars run. The weekend's earlier sessions are read from \(source).")
            }
        }
    }
}

private struct TyreSetRow: View {
    let row: BriefTyreRow
    let alloc: Allocation
    let weekend: Bool

    var body: some View {
        // Left of each dry compound across the weekend; else what's been used this session
        let cells: [(String, Int)] = weekend
            ? alloc.byCompound.map { ($0.0, max(0, $0.1 - (row.used[$0.0] ?? 0))) }
            : BriefWeekendTyres.compounds.compactMap { c in row.used[c].map { (c, $0) } }
        let used = BriefWeekendTyres.compounds.compactMap { c in row.used[c].map { "\($0)\(Theme.tyreShort(c))" } }.joined(separator: " ")
        HStack(spacing: 6) {
            Text(row.code)
                .font(.f1(size: 11.5, weight: .bold))
                .foregroundStyle(Tone.readable(row.colorHex))
                .frame(width: 34, alignment: .leading)
            HStack(spacing: 5) {
                ForEach(cells, id: \.0) { c, n in
                    Text("\(n)\(Theme.tyreShort(c))").font(.timing(11.5, weight: .medium)).foregroundStyle(Tone.compound(c))
                }
            }
        }
        .help(weekend ? "Used this weekend: \(used.isEmpty ? "none yet" : used)" : "")
    }
}

// MARK: - Rules

private struct RulesPage: View {
    let model: BriefModel

    private struct Row: Identifiable {
        var id: Int
        var tag: String
        var title: String
        var body: String
        var doc: BriefDoc?
        var special = false
    }

    var body: some View {
        if let event = model.event {
            let season = model.target?.season ?? 0
            let rows = rows(event)
            PageScroll {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("THIS WEEKEND'S RULES").font(.f1(size: 9.5, weight: .bold)).tracking(1.2).foregroundStyle(Theme.muted)
                        Spacer()
                        Text("From Pirelli's and the Race Director's notes").font(.f1(size: 10)).foregroundStyle(Theme.dim)
                    }
                    if rows.isEmpty { Message("Nothing out of the ordinary in this event's notes.") }
                    ForEach(rows) { r in rule(r) }
                    if let notes = event.notes, !event.noteSections.isEmpty {
                        Text(linked("Also in the", notes, label: "Race Director's notes").replacingSeparator() + AttributedString(": " + event.noteSections.joined(separator: " · ")))
                            .font(.f1(size: 11))
                            .foregroundStyle(Theme.muted)
                            .tint(Tone.amber300)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(CardFill())
                    }
                    Note("Only what's specific to this event. The standard \(season) rules aren't repeated.")
                }
            }
        } else {
            BriefEmpty(text: !model.weekendLoaded ? "Loading the FIA's notes…"
                : model.covered || !(model.target?.isPast ?? false) ? "This event's notes aren't out yet. The FIA publishes them during race week, and they'll show here."
                : "Pit Wall has no FIA documents for this event.")
        }
    }

    private func rows(_ event: BriefEvent) -> [Row] {
        var rows: [Row] = []
        let t = event.tyres
        if let cap = t?.stintCap {
            let maths = capMaths(cap, laps: model.circuit?.laps)
            let over = maths.map { " Over \(model.circuit?.laps ?? 0) laps that means at least \($0.stops) stops." } ?? ""
            rows.append(Row(id: rows.count, tag: "Tyres", title: "\(cap)-lap limit on every tyre set",
                            body: "Laps from every session count on that set, and a lap started counts in full. Race laps count from the start signal, not the formation lap.\(over)",
                            doc: t?.doc, special: true))
        }
        if let p = t?.pressures {
            rows.append(Row(id: rows.count, tag: "Tyres", title: "Minimum tyre pressures",
                            body: "Slicks start at \(String(format: "%.1f", p.front)) psi front and \(String(format: "%.1f", p.rear)) psi rear. The FIA checks them all weekend.",
                            doc: t?.doc))
        }
        for r in event.rules {
            let doc = r.doc.flatMap { n in event.documents.first { $0.num == n } ?? (event.notes?.num == n ? event.notes : nil) }
            rows.append(Row(id: rows.count, tag: r.tag, title: r.title, body: r.body, doc: doc))
        }
        return rows
    }

    private func rule(_ r: Row) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Chip(text: r.tag, fill: r.special ? Tone.amber400 : Tone.chip, ink: r.special ? .black : Tone.body, caps: true)
                .frame(width: 72, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(r.title).font(.f1(size: 12.5, weight: .bold)).foregroundStyle(Tone.text)
                Text(r.body).font(.f1(size: 11)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if let doc = r.doc { DocLink(doc: doc).font(.f1(size: 10.5)) }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(CardFill(special: r.special))
    }
}

private extension AttributedString {
    /// linked() puts " · " before the link; in running text it's a space
    func replacingSeparator() -> AttributedString {
        var s = self
        if let r = s.range(of: " · ") { s.replaceSubrange(r, with: AttributedString(" ")) }
        return s
    }
}

// MARK: - Grid and penalties

private struct GridPage: View {
    let store: PitwallStore
    let model: BriefModel

    var body: some View {
        let event = model.event, grid = model.grid, live = model.liveGrid
        if event == nil && grid.isEmpty && live.isEmpty {
            BriefEmpty(text: !model.weekendLoaded ? "Loading the FIA's documents…"
                : model.covered || !(model.target?.isPast ?? false) ? "No FIA documents for this event yet. Grid penalties and the stewards' decisions show here as they're published."
                : "Pit Wall has no FIA documents for this event.")
        } else {
            let drivers = Dictionary(store.drivers.map { ($0.num, $0) }, uniquingKeysWith: { a, _ in a })
            let stewards = (event?.stewards ?? []).filter { $0.kind != .grid }.sorted { ($0.doc.num ?? 0) > ($1.doc.num ?? 0) }
            let pending = event?.pending ?? []
            PageScroll {
                VStack(alignment: .leading, spacing: 8) {
                    Card("Race grid") {
                        if grid.isEmpty && live.isEmpty { Message("No grid penalties so far.") }
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(grid) { g in drop(g, drivers) }
                            ForEach(live) { call in liveCall(call, drivers) }
                        }
                        if let pu = event?.puReport {
                            let drops = event?.grid.filter { ($0.fact ?? "").range(of: "power unit|PU element", options: [.regularExpression, .caseInsensitive]) != nil }.count ?? 0
                            Rectangle().fill(Theme.line).frame(height: 1)
                            HStack(spacing: 8) {
                                Chip(text: "Power units", caps: true)
                                Text(drops > 0 ? "\(drops) new-element \(drops == 1 ? "penalty" : "penalties") this weekend." : "No new elements over the season limit so far.")
                                    .font(.f1(size: 11))
                                    .foregroundStyle(Theme.muted)
                                Spacer(minLength: 0)
                                DocLink(doc: pu, label: "Usage · \(DocLink.name(pu))").font(.f1(size: 11))
                            }
                        }
                    }
                    if !stewards.isEmpty || !pending.isEmpty {
                        Card("Stewards this weekend") {
                            VStack(spacing: 0) {
                                ForEach(Array(pending.enumerated()), id: \.element.id) { i, p in
                                    if i > 0 { Rectangle().fill(Theme.line).frame(height: 1) }
                                    summons(p, drivers)
                                }
                                ForEach(Array(stewards.enumerated()), id: \.element.id) { i, s in
                                    if i > 0 || !pending.isEmpty { Rectangle().fill(Theme.line).frame(height: 1) }
                                    decision(s, drivers)
                                }
                            }
                        }
                    }
                    footer(event)
                }
            }
        }
    }

    private func color(_ car: String?, _ drivers: [String: Driver]) -> String { car.flatMap { drivers[$0]?.colorHex } ?? "a1a1aa" }

    private func code(_ car: String?, _ code: String?, _ drivers: [String: Driver]) -> String {
        code ?? car.flatMap { drivers[$0]?.tla } ?? car.map { "#\($0)" } ?? "—"
    }

    private func codeChip(_ text: String, _ hex: String) -> some View {
        Text(text)
            .font(.f1(size: 11, weight: .black))
            .foregroundStyle(Theme.isLight(hex) ? .black : .white)
            .frame(width: 40, height: 18)
            .background(Color(hex: hex).gradient, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
    }

    private func drop(_ g: BriefGridDrop, _ drivers: [String: Driver]) -> some View {
        HStack(spacing: 10) {
            codeChip(code(g.car, g.code, drivers), color(g.car, drivers))
            VStack(alignment: .leading, spacing: 1) {
                Text("\(Text(g.driver ?? "Car \(g.car ?? "?")").bold().foregroundStyle(Tone.text))\(Text(g.car.map { " · #\($0)" } ?? "").foregroundStyle(Theme.muted))")
                    .font(.f1(size: 12))
                    .lineLimit(1)
                Text(linked([g.fact, g.fromEvent.map { "from the \($0)" }].compactMap { $0 }.joined(separator: " · "), BriefDoc(num: g.num, title: "", url: g.url, published: nil)))
                    .font(.f1(size: 11))
                    .foregroundStyle(Theme.muted)
                    .tint(Tone.amber300)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(g.decision ?? "")
            }
            Spacer(minLength: 0)
            Text(g.penaltyText).font(.f1(size: 15, weight: .black)).foregroundStyle(Tone.orange400).fixedSize()
        }
    }

    private func liveCall(_ c: BriefGridCall, _ drivers: [String: Driver]) -> some View {
        HStack(spacing: 10) {
            codeChip(code(c.car, nil, drivers), color(c.car, drivers))
            Text("\(c.reason.isEmpty ? "Race control" : c.reason)\(Text(" · race control, not yet filed").foregroundStyle(Theme.dim))")
                .font(.f1(size: 11.5))
                .foregroundStyle(Tone.body)
            Spacer(minLength: 0)
            Text(c.outcome.lowercased()).font(.f1(size: 12, weight: .black)).foregroundStyle(Tone.orange400).fixedSize()
        }
    }

    private func sessionShort(_ s: BriefStewardEntry) -> String {
        let name = s.session ?? ""
        if let m = name.firstMatch(of: #/^(?:Free )?Practice (\d)/#.ignoresCase()) { return "FP\(m.1)" }
        if name.range(of: "sprint (qualifying|shootout)", options: [.regularExpression, .caseInsensitive]) != nil { return "SQ" }
        switch name.lowercased() {
        case "sprint": return "Sprint"
        case "qualifying": return "Quali"
        case "race": return "Race"
        default: return s.doc.published.map { BriefFormat.date($0, BriefFormat.weekday) } ?? "—"
        }
    }

    private func row(when: String, who: String, hex: String, text: AttributedString, help: String, @ViewBuilder outcome: () -> some View) -> some View {
        HStack(spacing: 8) {
            Text(when).font(.f1(size: 10.5)).foregroundStyle(Theme.muted).frame(width: 44, alignment: .leading)
            Text(who).font(.f1(size: 11, weight: .black)).foregroundStyle(Tone.readable(hex)).frame(width: 40, alignment: .leading)
            Text(text)
                .font(.f1(size: 11.5))
                .foregroundStyle(Tone.body)
                .tint(Tone.amber300)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .help(help)
            outcome()
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 4)
        .hoverHighlight(cornerRadius: 6)
    }

    private func summons(_ p: BriefPendingDoc, _ drivers: [String: Driver]) -> some View {
        row(when: p.doc.published.map { BriefFormat.date($0, BriefFormat.weekday) } ?? "",
            who: p.cars.first.map { code($0, nil, drivers) } ?? "—", hex: color(p.cars.first, drivers),
            text: linked(p.doc.title.replacing(#/^Summons\s*-\s*/#.ignoresCase(), with: ""), p.doc), help: p.doc.title) {
            Text("Summoned")
                .font(.f1(size: 10.5, weight: .bold))
                .foregroundStyle(Tone.orange300)
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Tone.orange500.opacity(0.6)))
                .fixedSize()
        }
    }

    private func decision(_ s: BriefStewardEntry, _ drivers: [String: Driver]) -> some View {
        let car = s.car ?? s.cars.first
        let (fill, ink) = Self.outcomeStyle(s.kind)
        return row(when: sessionShort(s), who: car == nil && s.code == nil ? "—" : code(car, s.code, drivers), hex: color(car, drivers),
                   text: linked(s.kind == .lapsDeleted ? "Lap times deleted for track limits" : s.fact ?? s.doc.title, s.doc),
                   help: s.decision ?? s.doc.title) {
            Chip(text: s.kind == .lapsDeleted ? "Track limits" : s.label.isEmpty ? "Decision" : s.label, fill: fill, ink: ink)
        }
    }

    private static func outcomeStyle(_ k: BriefStewardKind) -> (Color, Color) {
        switch k {
        case .grid: (Tone.orange400, .black)
        case .penalty: (Tone.red500.opacity(0.15), Tone.red300)
        case .fine: (Tone.orange500.opacity(0.15), Tone.orange300)
        case .reprimand: (Theme.amber.opacity(0.15), Tone.amber300)
        case .warning: (Tone.chip, Tone.amber200)
        case .cleared, .info: (Tone.chip, Tone.body)
        case .lapsDeleted: (Tone.chip, Tone.amber300)
        }
    }

    private func footer(_ event: BriefEvent?) -> some View {
        HStack(spacing: 6) {
            Circle().fill(Theme.green).frame(width: 6, height: 6)
            Text(model.asOfReplay
                ? "The FIA's documents as they stood at this point of the replay."
                : "The FIA's documents are checked about every 15 min\(model.updatedAt.map { " · last change " + BriefFormat.date($0, BriefFormat.day) } ?? "").")
            Spacer(minLength: 8)
            if let event, let url = URL(string: event.docsUrl), !event.docsUrl.isEmpty {
                Link("All documents ›", destination: url)
                    .foregroundStyle(Tone.amber300.opacity(0.9))
                    .pointerStyle(.link)
            }
        }
        .font(.f1(size: 10))
        .foregroundStyle(Theme.dim)
    }
}
