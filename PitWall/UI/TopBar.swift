import SwiftUI

/// The header: the session (click it to pick another), time and laps remaining, track status,
/// track and local time, weather, where the data comes from, and the Calendar and Championship
/// buttons. Between sessions it looks ahead to the next one (Features/Season).
struct TopBar: View {
    let store: PitwallStore
    @Binding var showSessions: Bool
    static let height: CGFloat = 44

    var body: some View {
        let next = store.isBetweenSessions ? SeasonSchedule.shared.next : nil
        HStack(spacing: 16) {
            HStack(spacing: 7) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(LinearGradient(colors: [Color(hex: "ff2a1f"), Theme.red], startPoint: .top, endPoint: .bottom))
                    .frame(width: 4, height: 18)
                    .skewed()
                Text("PIT WALL").font(.f1(size: 13.5, weight: .black)).tracking(1.6)
            }
            .fixedSize()

            // Title, clocks and weather, giving way in a set order as the window narrows
            HeaderStrip {
                HStack(spacing: 10) {
                    TitleButton { showSessions = true } label: {
                        ViewThatFits(in: .horizontal) {
                            title(next, short: false)
                            title(next, short: true)
                        }
                    }
                    if next == nil { TrackStatusPill(code: store.header.trackStatus).fixedSize() }
                }
                .animation(Theme.fade, value: next?.session.name)

                ZStack {
                    if let next {
                        NextSessionClock(next: next)
                    } else if store.source != .none {
                        SessionClock(store: store)
                            .transition(.opacity)
                    }
                }

                ZStack {
                    if store.source != .none, let weather = store.header.weather {
                        WeatherCard(weather: weather)
                            .transition(.opacity)
                    }
                }
            }

            SourceChip(store: store)
                .fixedSize()

            HStack(spacing: 6) {
                UpdateButton()
                SeasonButtons(store: store)
            }
            .fixedSize()
        }
        .padding(.leading, 88) // the window's traffic lights sit over the bar
        .padding(.trailing, 10)
        .frame(height: Self.height)
        .background(
            LinearGradient(colors: [Color(hex: "151518"), Color(hex: "0f0f11")], startPoint: .top, endPoint: .bottom)
        )
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
        .animation(Theme.fade, value: store.source)
        .animation(Theme.fade, value: next?.session.name)
        .animation(Theme.snappy, value: Updater.shared.release?.version)
        .task { SeasonSchedule.shared.start(account: store.account) }
    }

    /// The session on the board, or between sessions the next one; short is "Abu Dhabi GP · Quali"
    @ViewBuilder private func title(_ next: SeasonSchedule.NextUp?, short: Bool) -> some View {
        if let next {
            NextSessionTitle(next: next, short: short)
        } else if let meeting = store.header.meeting ?? store.session?.meetingName {
            let name = store.header.name ?? store.session?.name
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(short ? Self.shortMeeting(meeting) : meeting).font(.f1(size: 15, weight: .bold)).lineLimit(1)
                if let name {
                    Text("·").foregroundStyle(Theme.faint)
                    Text(short ? SeasonSchedule.shortName(name) : name).font(.f1(size: 15, weight: .semibold)).foregroundStyle(Theme.muted).lineLimit(1)
                }
            }
            .truncationMode(.tail)
        } else {
            Text("Sessions").font(.f1(size: 15, weight: .bold)).foregroundStyle(Theme.muted).lineLimit(1)
        }
    }

    /// "Abu Dhabi Grand Prix" → "Abu Dhabi GP"
    static func shortMeeting(_ name: String) -> String {
        name.replacingOccurrences(of: "Grand Prix", with: "GP")
    }
}

/// The header's middle: the title, the clocks and the weather, each with narrower forms (a
/// ViewThatFits). As the window narrows they give way in this order, so the clocks keep both
/// times the longest: the weather drops humidity and rain, the clocks their time zones, the title
/// shortens, the weather goes, the lap field folds into Remaining, and only then do the clocks
/// lose your time and the title truncate. What's left over spaces them out.
struct HeaderStrip: Layout {
    /// The least room between two parts
    var gap: CGFloat = 24
    /// Which form the title, clocks and weather show at each step; a part with fewer forms keeps its last
    private static let steps: [(title: Int, clocks: Int, weather: Int)] = [
        (0, 0, 0), (0, 0, 1), (0, 1, 1), (1, 1, 1), (1, 1, 2), (1, 2, 2), (1, 3, 2), (1, 4, 2),
    ]

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let height = subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0
        if let width = proposal.width, width.isFinite { return CGSize(width: width, height: proposal.height ?? height) }
        let widest = subviews.map { $0.sizeThatFits(.unspecified).width }
        return CGSize(width: widest.reduce(0, +) + gap * CGFloat(max(0, widest.filter { $0 > 0 }.count - 1)), height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 3 else { return }
        let forms = subviews.map(Self.widths)
        func width(_ part: Int, _ form: Int) -> CGFloat { forms[part][min(form, forms[part].count - 1)] }
        func gaps(_ w: [CGFloat]) -> CGFloat { gap * CGFloat(max(0, w.filter { $0 > 0 }.count - 1)) }

        var chosen = Self.steps.last!
        var widths = [CGFloat]()
        for step in Self.steps {
            let w = [width(0, step.title), width(1, step.clocks), width(2, step.weather)]
            if w.reduce(0, +) + gaps(w) <= bounds.width {
                chosen = step
                widths = w
                break
            }
        }
        if widths.isEmpty {
            // Nothing fits whole: the title truncates to what's left
            let clocks = width(1, chosen.clocks), weather = width(2, chosen.weather)
            let rest = bounds.width - clocks - weather - gaps([1, clocks, weather])
            widths = [max(0, rest), clocks, weather]
        }

        // The spare room goes evenly into the two gaps, so the clocks sit between title and weather
        let spare = max(0, bounds.width - widths.reduce(0, +) - gaps(widths))
        let between = widths[2] > 0 ? 2.0 : 1.0
        var x = bounds.minX
        for (i, view) in subviews.enumerated() {
            let w = widths[i]
            // A hair over the form's width, so its ViewThatFits picks that same form
            view.place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading, proposal: ProposedViewSize(width: w + 0.5, height: bounds.height))
            if w > 0 { x += w + gap + (i < Int(between) ? spare / between : 0) }
        }
    }

    /// A part's forms, widest first: each found by offering a point less than the one before.
    /// It stops at a form that fills whatever it's offered (one that truncates) or at nothing.
    private static func widths(of view: LayoutSubview) -> [CGFloat] {
        var list = [view.sizeThatFits(.unspecified).width]
        while list.count < 8, let last = list.last, last > 0 {
            let offer = last - 1
            let w = view.sizeThatFits(ProposedViewSize(width: offer, height: nil)).width
            if w > offer || w >= offer - 0.5 { break }
            list.append(w)
        }
        return list
    }
}

/// The title as a button: it opens the session picker (⌘O), in place of a separate Sessions button
private struct TitleButton<Label: View>: View {
    let action: () -> Void
    @ViewBuilder var label: () -> Label
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                label()
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(hover ? Theme.text : Theme.dim)
            }
            .padding(.horizontal, 8)
            .frame(height: 32)
            .background(Color.white.opacity(hover ? 0.07 : 0), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.12), value: hover)
        .keyboardShortcut("o", modifiers: .command)
        .help("Pick a session to replay, or follow live (⌘O)")
        .padding(.leading, -8) // the text lines up where the title always was
    }
}

private extension View {
    /// The logo's red bar leans forward, like F1's
    func skewed() -> some View {
        transformEffect(CGAffineTransform(a: 1, b: 0, c: -0.22, d: 1, tx: 2, ty: 0))
    }
}

/// Track clear, yellow, safety car, red: solid like the extension's, and it pops when it changes
private struct TrackStatusPill: View {
    let code: String?

    var body: some View {
        ZStack {
            if let status = Theme.trackStatus(code) {
                Text(status.label.uppercased())
                    .font(.f1(size: 11, weight: .black))
                    .tracking(0.9)
                    .foregroundStyle(Color.black.opacity(0.88))
                    .padding(.horizontal, 8)
                    .frame(height: 22)
                    .background(
                        LinearGradient(colors: [status.color, status.color.opacity(0.82)], startPoint: .top, endPoint: .bottom),
                        in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                    )
                    .shadow(color: status.color.opacity(code == "1" ? 0 : 0.45), radius: 8)
                    .fixedSize()
                    .id(code)
                    .transition(.asymmetric(insertion: .scale(scale: 1.25).combined(with: .opacity), removal: .opacity))
            }
        }
        .animation(.spring(response: 0.38, dampingFraction: 0.6), value: code)
    }
}

/// Time (and in races laps) remaining, the lap, and the track's and your clocks. Ticks once a
/// second, and the lap rolls as it changes. Narrower forms drop the time zones, then fold the lap
/// field into Remaining, then your time (HeaderStrip decides when).
private struct SessionClock: View {
    let store: PitwallStore

    private static let zone: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "zzz"
        return f
    }()

    var body: some View {
        let h = store.header
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let now = store.trackNow()
            let offset = Format.gmtOffset(h.gmtOffset ?? store.session?.gmtOffset)
            let track = Format.trackClock(now, offset: offset)
            let yours = Format.localClock(now)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 20) {
                    remaining(h, now)
                    lap(h)
                    HeaderField(label: "Track time", zone: NextSessionClock.utcLabel(offset), value: track)
                    HeaderField(label: "Your time", zone: Self.zone.string(from: Date()), value: yours, accent: Color(hex: "bae6fd"))
                }
                HStack(spacing: 18) {
                    remaining(h, now)
                    lap(h)
                    HeaderField(label: "Track time", value: track)
                    HeaderField(label: "Your time", value: yours, accent: Color(hex: "bae6fd"))
                }
                HStack(spacing: 16) {
                    remaining(h, now)
                    HeaderField(label: "Track time", value: track)
                    HeaderField(label: "Your time", value: yours, accent: Color(hex: "bae6fd"))
                }
                HStack(spacing: 16) {
                    remaining(h, now)
                    HeaderField(label: "Track time", value: track)
                }
                remaining(h, now)
            }
        }
    }

    /// The time left and, in a race, the laps: "52:46 · 14 laps"
    @ViewBuilder private func remaining(_ h: HeaderSnapshot, _ now: Double) -> some View {
        let laps = Self.lapsLeft(h)
        if let clock = h.clock {
            HeaderField(label: "Remaining", value: Format.duration(clock.remaining(at: now)), suffix: laps.map { " · \($0)" }, suffixAccent: Theme.muted)
        } else if let laps {
            HeaderField(label: "Remaining", value: laps)
        }
    }

    @ViewBuilder private func lap(_ h: HeaderSnapshot) -> some View {
        if let lap = h.lap, let total = h.totalLaps {
            HeaderField(label: "Lap", value: "\(lap)", suffix: " / \(total)", rolls: true)
        }
    }

    /// Laps still to run, the one under way included: "14 laps", "final lap", "finished"
    static func lapsLeft(_ h: HeaderSnapshot) -> String? {
        guard let lap = h.lap, let total = h.totalLaps, total > 0 else { return nil }
        if h.finished { return "finished" }
        let left = total - max(lap, 1) + 1
        return left <= 1 ? "final lap" : "\(left) laps"
    }
}

/// A caps label over a bold value whose digits roll when it changes
struct HeaderField: View {
    let label: String
    var zone: String?
    let value: String
    var suffix: String?
    var suffixAccent: Color = Theme.dim
    var accent: Color = Theme.text
    /// Roll the digits when the value changes. Only for values that change now and then: a
    /// clock rolling every second would keep the window redrawing.
    var rolls = false

    var body: some View {
        VStack(alignment: .leading, spacing: -1) {
            HStack(spacing: 4) {
                Text(label.uppercased()).tracking(0.9).foregroundStyle(Theme.dim)
                if let zone { Text(zone).foregroundStyle(Theme.faint) }
            }
            .font(.caps(9))
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                if rolls {
                    // Core Animation rolls it: a SwiftUI roll redraws the whole header every frame
                    RollingText(text: value, size: 15.5, weight: .bold, color: accent, alignment: .left)
                        .alignmentGuide(.firstTextBaseline) { $0.height + F1Font.ns(15.5, .bold).descender }
                } else {
                    Text(value)
                        .font(.timing(15.5, weight: .bold))
                        .foregroundStyle(accent)
                }
                if let suffix {
                    Text(suffix).font(.timing(12, weight: .semibold)).foregroundStyle(suffixAccent)
                }
            }
        }
        .fixedSize() // in a narrow window the title gives way, not the clocks
    }
}

/// Track and air temperature, humidity, wind and rain, in one card like the extension's
private struct WeatherCard: View {
    let weather: WeatherSnapshot

    var body: some View {
        ViewThatFits(in: .horizontal) {
            card(full: true)
            card(full: false)
            // A real (empty) form, so the card can give way altogether: EmptyView isn't one
            Color.clear.frame(width: 0, height: 0)
        }
        .help("Track and air temperature, humidity, wind and rain")
    }

    private func card(full: Bool) -> some View {
        let w = weather
        return HStack(spacing: 14) {
            if let track = w.track { item("Track", String(format: "%.1f°", track), Color(hex: "fdba74")) }
            if let air = w.air { item("Air", String(format: "%.1f°", air), Color(hex: "7dd3fc")) }
            if full, let humidity = w.humidity { item("Humidity", String(format: "%.0f%%", humidity), Theme.text) }
            if let wind = w.wind { item("Wind", String(format: "%.1f", wind), Theme.text, unit: "m/s") }
            if full || w.rain { item("Rain", w.rain ? "Yes" : "No", w.rain ? Color(hex: "60a5fa") : Theme.text) }
        }
        .padding(.horizontal, 11)
        .frame(height: 34)
        .background(Theme.secondary.opacity(0.45), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
        .fixedSize()
    }

    private func item(_ label: String, _ value: String, _ color: Color, unit: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: -2) {
            Text(label.uppercased()).font(.caps(8.5)).tracking(0.8).foregroundStyle(Theme.dim)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                // Rolls through Core Animation when the weather updates (once a minute)
                RollingText(text: value, size: 13.5, weight: .bold, color: color, alignment: .left)
                    .alignmentGuide(.firstTextBaseline) { $0.height + F1Font.ns(13.5, .bold).descender }
                if let unit { Text(unit).font(.f1(size: 9.5, weight: .semibold)).foregroundStyle(Theme.dim) }
            }
        }
    }
}

/// What the board shows and where it comes from. Click it for the live delay and the topics F1 sends.
private struct SourceChip: View {
    let store: PitwallStore
    @State private var open = false
    @State private var hover = false

    var body: some View {
        Button { open.toggle() } label: {
            HStack(spacing: 5) {
                PulseDot(color: dotColor, size: 7, pulsing: pulsing).frame(width: 14, height: 14)
                Text(label)
                    .font(.f1(size: 11.5, weight: .bold))
                    .lineLimit(1)
                    .contentTransition(.interpolate)
            }
            .padding(.leading, 6).padding(.trailing, 11)
            .frame(height: 28)
            .background(Theme.secondary.opacity(hover ? 0.95 : 0.6), in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.line, lineWidth: 1))
            .animation(Theme.fade, value: label)
            .animation(.easeOut(duration: 0.12), value: hover)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .popover(isPresented: $open, arrowEdge: .bottom) { details.padding(14).frame(width: 300) }
    }

    private var label: String {
        switch store.source {
        case .none: return store.account.isSignedIn ? "No session · F1 TV" : "No session"
        case .live:
            switch store.status {
            case .connecting: return "Connecting to F1…"
            case .waiting: return "Live · waiting for a session"
            case .offline: return "Offline"
            case .error: return "Live · error"
            default:
                let via = store.feed?.withToken == true ? "F1 TV" : "free feed"
                return store.liveDelay > 0 ? "Live · \(via) · \(Int(store.liveDelay)) s behind" : "Live · \(via)"
            }
        case .replay:
            if let p = store.replay?.loadProgress { return "Loading · \(Int(p * 100))%" }
            guard store.status != .error, let r = store.replay else { return "Replay · error" }
            return (["Replay", r.origin] + [r.note].compactMap { $0 }).joined(separator: " · ")
        }
    }

    /// Live, connecting and loading breathe; a replay that's ready holds still
    private var pulsing: Bool {
        switch store.status {
        case .connected: store.source == .live
        case .connecting, .loading, .waiting: true
        default: store.replay?.loadProgress != nil || store.replay?.note != nil
        }
    }

    private var dotColor: Color {
        switch store.status {
        case .connected, .ready: store.source == .live ? Theme.red : Theme.green
        case .connecting, .loading, .waiting: Theme.amber
        case .error, .offline: Color(hex: "ef4444")
        case .idle: Theme.faint
        }
    }

    @ViewBuilder private var details: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(label).font(.f1(size: 13, weight: .semibold))
            if let error = store.error {
                Text(error).font(.f1(size: 12)).foregroundStyle(Color(hex: "f87171")).fixedSize(horizontal: false, vertical: true)
            }
            if store.source == .live || store.source == .none {
                VStack(alignment: .leading, spacing: 4) {
                    Stepper(value: Binding(get: { store.liveDelay }, set: { store.liveDelay = $0 }), in: 0...300, step: 1) {
                        Text("Live delay: \(Int(store.liveDelay)) s").font(.f1(size: 12))
                    }
                    Text("Hold live data back to match the stream you're watching.")
                        .font(.f1(size: 11)).foregroundStyle(Theme.muted)
                }
            }
            if let feed = store.feed {
                Divider()
                Text(feed.withToken ? "Sent with your F1 TV sign-in" : "F1's free feed (sign in for car data and radio)")
                    .font(.f1(size: 11)).foregroundStyle(Theme.muted)
                Text(feed.topics.sorted().joined(separator: " · "))
                    .font(.f1(size: 10.5)).foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
