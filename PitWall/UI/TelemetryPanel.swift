import AppKit
import SwiftUI

/// Speed, gear, RPM and pedals for the picked drivers (the leader when none are picked), with a
/// 20-second trace of speed, throttle and brake. Up to three, always in running order, with the
/// gap between each two and what the last lap did to it (TelemetryCompare). A port of the
/// extension's src/widgets/Telemetry.tsx.
///
/// Everything that moves with the car is Core Animation layers in an AppKit view per card
/// (`GaugesView`): it sets them 8 times a second at most and lets Core Animation glide between
/// samples, so a tick never goes through SwiftUI or makes the window lay out the board again.
/// SwiftUI only lays out the cards, and animates them when drivers are picked, dropped or swap places.
struct TelemetryPanel: View {
    let store: PitwallStore
    static let traceMs: Double = 20_000
    /// A card's least width with the cards side by side; narrower, they stack
    static let cardMinWidth: CGFloat = 230

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Only the running order, not the timing itself, so a timing update redraws the gap strips
        // alone and not the panel
        let place = Dictionary(store.runningOrder.enumerated().map { ($1, $0 + 1) }, uniquingKeysWith: { a, _ in a })
        let picked = Array(store.selected.prefix(PitwallStore.maxSelected)).sorted { (place[$0] ?? 99) < (place[$1] ?? 99) }
        let nums = picked.isEmpty ? (store.leader.map { [$0] } ?? []) : picked
        Panel {
            if nums.isEmpty {
                note(store.source == .none ? "No session" : "Waiting for car data")
            } else if !store.hasCarData && store.source == .live && store.feed?.withToken != true {
                note("Telemetry comes with your F1 TV sign-in (click the session name, or ⌘O, to sign in)")
            } else if !store.hasCarData && store.source == .replay && store.replay?.origin == "OpenF1" {
                note("Loading telemetry from OpenF1…")
            } else {
                VStack(spacing: 6) {
                    CompareBar(store: store, picked: picked)
                    GeometryReader { geo in
                        let n = CGFloat(nums.count)
                        let sideBySide = geo.size.width >= n * Self.cardMinWidth + (n - 1) * GapStrip.width
                        let layout = sideBySide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
                        layout {
                            ForEach(Self.items(nums)) { item in
                                switch item.kind {
                                case .card(let num):
                                    TelemetryCard(store: store, num: num, driver: store.driver(num), position: place[num],
                                                  isLeaderFallback: picked.isEmpty)
                                        .equatable()
                                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                                        .transition(cardTransition)
                                case .gap(let ahead, let behind):
                                    LiveGapStrip(store: store, ahead: ahead, behind: behind, vertical: !sideBySide)
                                        .transition(.opacity)
                                }
                            }
                        }
                    }
                }
                .padding(8)
                .animation(reduceMotion ? Theme.fade : Theme.glide, value: nums)
            }
        }
    }

    private var cardTransition: AnyTransition {
        reduceMotion
            ? .opacity
            : .asymmetric(
                insertion: .scale(scale: 0.94).combined(with: .opacity),
                removal: .scale(scale: 0.97).combined(with: .opacity)
            )
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.f1(size: 12.5))
            .foregroundStyle(Theme.muted)
            .multilineTextAlignment(.center)
            .padding()
            .transition(.opacity)
    }

    /// The cards in running order, with a gap strip between each two
    struct Item: Identifiable {
        enum Kind { case card(String), gap(ahead: String, behind: String) }
        let id: String
        let kind: Kind
    }

    static func items(_ nums: [String]) -> [Item] {
        var items: [Item] = []
        for (i, num) in nums.enumerated() {
            if i > 0 { items.append(Item(id: "gap-\(nums[i - 1])-\(num)", kind: .gap(ahead: nums[i - 1], behind: num))) }
            items.append(Item(id: num, kind: .card(num)))
        }
        return items
    }
}

private struct TelemetryCard: View, Equatable {
    let store: PitwallStore
    let num: String
    let driver: Driver?
    /// In the running order
    let position: Int?
    let isLeaderFallback: Bool

    static func == (a: Self, b: Self) -> Bool {
        a.num == b.num && a.driver == b.driver && a.position == b.position && a.isLeaderFallback == b.isLeaderFallback
    }

    var body: some View {
        let hex = driver?.colorHex ?? "808080"
        let team = Color(hex: hex)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                if let position {
                    Text("P\(position)")
                        .font(.f1(size: 12, weight: .black))
                        .foregroundStyle(Theme.muted)
                        .contentTransition(.numericText(value: Double(position)))
                }
                DriverBadge(tla: driver?.tla ?? num, colorHex: hex, size: 13)
                Text("#\(num)")
                    .font(.f1(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.muted)
                if isLeaderFallback {
                    Text("LEADER")
                        .font(.caps(9))
                        .tracking(0.9)
                        .foregroundStyle(Theme.muted)
                        .padding(.horizontal, 6)
                        .frame(height: 16)
                        .background(Theme.border.opacity(0.8), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .help("Click drivers in the timing tower to choose")
                }
                Spacer(minLength: 4)
                Text((driver?.team ?? "").uppercased())
                    .font(.caps(9.5))
                    .tracking(0.9)
                    .foregroundStyle(Theme.dim)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .layoutPriority(-1)
            }
            .frame(height: 20)

            Gauges(store: store, num: num, color: hex)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
            ZStack(alignment: .top) {
                shape.fill(Theme.secondary.opacity(0.55))
                // A wash of the team's colour behind the badge
                LinearGradient(colors: [team.opacity(0.10), team.opacity(0)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 64)
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(Theme.line, lineWidth: 1))
        }
    }
}

/// Speed and gear, the RPM lights, the trace and the pedal bars
private struct Gauges: NSViewRepresentable {
    let store: PitwallStore
    let num: String
    let color: String

    func makeNSView(context: Context) -> GaugesView { GaugesView(store: store) }

    func updateNSView(_ view: GaugesView, context: Context) {
        view.num = num
        view.color = NSColor(Color(hex: color))
    }
}

// MARK: - The gauges

/// One car's telemetry as Core Animation layers. Checks 8 times a second while on screen; when the
/// sample or the playhead moved it sets the layers (values, lights, trace paths) and starts short
/// linear animations for the pedal bars and the trace's scroll, which Core Animation runs between
/// ticks. A paused board sets nothing and animates nothing.
final class GaugesView: NSView {
    private weak var store: PitwallStore?
    private var timer: Timer?

    var num = "" {
        didSet { if num != oldValue { refresh() } }
    }
    var color = NSColor.white {
        didSet { if color != oldValue { applyColor() } }
    }

    // How long a value glides to the next sample (samples come every 250 ms, ticks every 125)
    private static let barGlide: CFTimeInterval = 0.12
    // A touch longer than a tick, so the trace scrolls at an even speed instead of stopping between ticks
    private static let scrollGlide: CFTimeInterval = 0.15

    // RPM lights: 4 green, 3 red, 3 purple, the first at 9,500 rpm and the last at the limiter
    private static let lightCount = 10
    private static let lightsFrom: Float = 9_500
    private static let lightsTo: Float = 12_000

    // Fonts and colours, made once
    private static let capsFont = F1Font.ns(9.5, .semibold)
    private static let bigTall = F1Font.ns(29, .bold)
    private static let bigCompact = F1Font.ns(22, .bold)
    private static let unitFont = F1Font.ns(10.5, .semibold)
    private static let rpmFont = F1Font.ns(11.5, .bold)
    private static let noteFont = F1Font.ns(10.5)
    private static let value = NSColor(Color(hex: "fafafa"))
    private static let dim = NSColor(Theme.dim)
    private static let rpmText = NSColor(Color(hex: "d4d4d8"))
    private static let off = NSColor(Theme.border)
    private static let traceFill = NSColor(Color(hex: "18181b")).withAlphaComponent(0.55)
    private static let barTrack = NSColor(white: 1, alpha: 0.06)
    private static let green = NSColor(Theme.green)
    private static let red = NSColor(Color(hex: "ef4444"))
    private static let purple = NSColor(Theme.purple)
    private static let lightColors: [NSColor] = (0..<lightCount).map { $0 < 4 ? green : $0 < 7 ? red : purple }

    // Values
    private let speedCaps = GaugeText(capsFont, dim, kern: 0.9)
    private let gearCaps = GaugeText(capsFont, dim, kern: 0.9)
    private let speedValue = GaugeText(bigTall, value)
    private let speedUnit = GaugeText(unitFont, dim)
    private let gearValue = GaugeText(bigTall, value)
    private let rpmValue = GaugeText(rpmFont, rpmText, align: .right)
    private var lights: [CALayer] = []

    // The trace: a clipped box with the paths on a layer that scrolls left as time passes
    private let traceBox = CALayer()
    private let midline = CAShapeLayer()
    private let scroller = CALayer()
    private let speedArea = CAGradientLayer()
    private let speedAreaMask = CAShapeLayer()
    private let speedLine = CAShapeLayer()
    private let throttleLine = CAShapeLayer()
    private let brakeLine = CAShapeLayer()
    private let traceNote = GaugeText(noteFont, dim, align: .center)

    // Throttle and brake
    private struct PedalBar {
        let label: GaugeText
        let track = CALayer()
        let fill = CAGradientLayer()
        let percent: GaugeText
    }
    private let bars: [PedalBar] = [
        PedalBar(label: GaugeText(capsFont, dim, kern: 0.9), percent: GaugeText(rpmFont, NSColor(Color(hex: "4ade80")), align: .right)),
        PedalBar(label: GaugeText(capsFont, dim, kern: 0.9), percent: GaugeText(rpmFont, NSColor(Color(hex: "f87171")), align: .right)),
    ]

    // What's shown
    private var shownAt = Double.nan
    private var shownGen = -1
    private var shownResync = -1
    private var shownLit = -1
    private var barWidths: [CGFloat] = [0, 0]
    private var laidOut = CGSize.zero
    private var compact = false
    private var valueBaseline: CGFloat = 0
    private var traceRect = CGRect.zero
    private var barTrackWidth: CGFloat = 0
    /// Trace time origin (ms): path x is (t - t0) × pxPerMs
    private var t0: Double = 0
    private var pxPerMs: CGFloat = 0

    init(store: PitwallStore) {
        self.store = store
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        build()
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override var wantsUpdateLayer: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private func build() {
        guard let root = layer else { return }
        speedCaps.set("SPEED")
        gearCaps.set("GEAR")
        speedUnit.set("km/h")
        traceNote.set("Building trace…")
        for t in [speedCaps, gearCaps, speedValue, speedUnit, gearValue, rpmValue] { root.addSublayer(t.layer) }

        for i in 0..<Self.lightCount {
            let l = CALayer()
            l.backgroundColor = Self.off.cgColor
            l.shadowColor = Self.lightColors[i].cgColor
            l.shadowOffset = .zero
            l.shadowRadius = 3
            l.shadowOpacity = 0
            root.addSublayer(l)
            lights.append(l)
        }

        traceBox.backgroundColor = Self.traceFill.cgColor
        traceBox.cornerRadius = 6
        traceBox.masksToBounds = true
        midline.strokeColor = Self.off.cgColor
        midline.lineWidth = 1
        midline.lineDashPattern = [2, 3]
        midline.fillColor = nil
        traceBox.addSublayer(midline)
        scroller.anchorPoint = .zero
        traceBox.addSublayer(scroller)
        speedArea.mask = speedAreaMask
        speedArea.startPoint = CGPoint(x: 0.5, y: 0)
        speedArea.endPoint = CGPoint(x: 0.5, y: 1)
        scroller.addSublayer(speedArea)
        for (line, color, width) in [(speedLine, NSColor.white, 1.5), (throttleLine, Self.green, 1.25), (brakeLine, Self.red, 1.25)] {
            line.fillColor = nil
            line.strokeColor = color.cgColor
            line.lineWidth = width
            line.lineJoin = .round
            line.lineCap = .round
            scroller.addSublayer(line)
        }
        throttleLine.opacity = 0.9
        brakeLine.opacity = 0.9
        traceBox.addSublayer(traceNote.layer)
        root.addSublayer(traceBox)

        let gradients: [(NSColor, NSColor)] = [
            (NSColor(Color(hex: "15803d")), NSColor(Color(hex: "4ade80"))),
            (NSColor(Color(hex: "b91c1c")), NSColor(Color(hex: "f87171"))),
        ]
        for (i, bar) in bars.enumerated() {
            bar.label.set(i == 0 ? "THR" : "BRK")
            bar.track.backgroundColor = Self.barTrack.cgColor
            bar.track.masksToBounds = true
            bar.fill.colors = [gradients[i].0.cgColor, gradients[i].1.cgColor]
            bar.fill.startPoint = CGPoint(x: 0, y: 0.5)
            bar.fill.endPoint = CGPoint(x: 1, y: 0.5)
            bar.fill.anchorPoint = .zero
            bar.track.addSublayer(bar.fill)
            root.addSublayer(bar.label.layer)
            root.addSublayer(bar.track)
            root.addSublayer(bar.percent.layer)
        }
        applyColor()
    }

    private func applyColor() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        speedLine.strokeColor = color.withAlphaComponent(0.9).cgColor
        speedArea.colors = [color.withAlphaComponent(0.17).cgColor, color.withAlphaComponent(0.01).cgColor]
        CATransaction.commit()
    }

    // MARK: Ticking

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        timer?.invalidate()
        timer = nil
        guard window != nil else { return }
        applyScale()
        let t = Timer(timeInterval: 0.125, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        t.tolerance = 0.02
        RunLoop.main.add(t, forMode: .common)
        timer = t
        refresh()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        applyScale()
    }

    private func applyScale() {
        let scale = window?.backingScaleFactor ?? 2
        for t in allText { t.layer.contentsScale = scale }
        for l in [midline, speedAreaMask, speedLine, throttleLine, brakeLine] { l.contentsScale = scale }
    }

    private var allText: [GaugeText] {
        [speedCaps, gearCaps, speedValue, speedUnit, gearValue, rpmValue, traceNote] + bars.flatMap { [$0.label, $0.percent] }
    }

    private func tick() {
        guard let store else { return }
        let at = store.trackNow()
        let gen = store.buffers.generation
        guard at != shownAt || gen != shownGen || store.resync != shownResync else { return }
        // A seek or a new source jumps; playback glides
        let jump = store.resync != shownResync || shownAt.isNaN || at < shownAt
        show(at: at, animated: !jump)
    }

    /// Shows the current sample now, with nothing gliding (a new driver, a new size)
    private func refresh() {
        guard let store, laidOut != .zero else { return }
        t0 = 0
        show(at: store.trackNow(), animated: false)
    }

    // MARK: Layout

    override func layout() {
        super.layout()
        guard bounds.size != laidOut, bounds.width > 0, bounds.height > 0 else { return }
        laidOut = bounds.size
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        arrange()
        CATransaction.commit()
        refresh()
    }

    /// Places everything for the view's size: the extension's column (values, lights, trace, bars)
    /// when there's height for it, otherwise a compact card with the bars beside the values
    private func arrange() {
        let w = bounds.width, h = bounds.height
        compact = h < 150
        let big = compact ? Self.bigCompact : Self.bigTall
        speedValue.font = big
        gearValue.font = big

        let caps = Self.capsFont
        let capsBaseline = ceil(caps.ascender)
        valueBaseline = capsBaseline + (compact ? 4 : 6) + ceil(big.capHeight)
        let valuesBottom = valueBaseline + 2
        speedCaps.place(x: 0, baseline: capsBaseline)
        // Gear sits clear of the widest speed and its unit
        let gearX = GaugeText.width("888", big) + 4 + GaugeText.width("km/h", Self.unitFont) + (compact ? 16 : 24)
        gearCaps.place(x: gearX, baseline: capsBaseline)
        gearValue.place(x: gearX, baseline: valueBaseline)
        let gearRight = gearX + GaugeText.width("8", big) + 4

        let rpmWidth = GaugeText.width("88.8k", Self.rpmFont) + 2
        let lightH: CGFloat = compact ? 6 : 8
        if compact {
            // The pedal bars beside the values, the lights under them, then the trace if there's room
            let x = gearRight + 18
            placeBars(x: x, width: max(w - x, 60), midYs: [capsBaseline + 3, valuesBottom - 7], height: 6)
            let lightsY = valuesBottom + 8
            placeLights(x: 0, midY: lightsY, width: w - rpmWidth - 10, height: lightH)
            rpmValue.place(right: w, width: rpmWidth, midY: lightsY)
            let top = lightsY + lightH / 2 + 8
            traceRect = CGRect(x: 0, y: top, width: w, height: h - top)
        } else {
            let lightsY = valuesBottom + 14
            placeLights(x: 0, midY: lightsY, width: w - rpmWidth - 10, height: lightH)
            rpmValue.place(right: w, width: rpmWidth, midY: lightsY)
            let brk = h - 6, thr = brk - 20
            placeBars(x: 0, width: w, midYs: [thr, brk], height: 8)
            let top = lightsY + lightH / 2 + 12
            traceRect = CGRect(x: 0, y: top, width: w, height: thr - 4 - 12 - top)
        }

        let showTrace = traceRect.height >= 14 && traceRect.width > 20
        traceBox.isHidden = !showTrace
        if showTrace {
            traceBox.frame = traceRect
            let mid = CGMutablePath()
            mid.move(to: CGPoint(x: 0, y: traceRect.height / 2))
            mid.addLine(to: CGPoint(x: traceRect.width, y: traceRect.height / 2))
            midline.frame = CGRect(origin: .zero, size: traceRect.size)
            midline.path = mid
            scroller.bounds = CGRect(origin: .zero, size: CGSize(width: 1, height: traceRect.height))
            scroller.position = .zero
            for l in [speedLine, throttleLine, brakeLine] { l.frame = CGRect(origin: .zero, size: CGSize(width: 1, height: traceRect.height)) }
            traceNote.place(centerIn: CGRect(origin: .zero, size: traceRect.size))
        }
    }

    private func placeLights(x: CGFloat, midY: CGFloat, width: CGFloat, height: CGFloat) {
        let n = CGFloat(Self.lightCount)
        let gap: CGFloat = width / n > 14 ? 4 : 3
        let lw = max(2, (width - gap * (n - 1)) / n)
        for (i, l) in lights.enumerated() {
            l.frame = CGRect(x: x + CGFloat(i) * (lw + gap), y: midY - height / 2, width: lw, height: height)
            l.cornerRadius = min(height, lw) / 2
            l.shadowPath = CGPath(roundedRect: l.bounds, cornerWidth: l.cornerRadius, cornerHeight: l.cornerRadius, transform: nil)
        }
    }

    private func placeBars(x: CGFloat, width: CGFloat, midYs: [CGFloat], height: CGFloat) {
        let labelW = GaugeText.width("BRK", Self.capsFont) + 8
        let pctW = GaugeText.width("100%", Self.rpmFont) + 2
        barTrackWidth = max(width - labelW - pctW - 8, 10)
        for (i, bar) in bars.enumerated() {
            let mid = midYs[i]
            bar.label.place(x: x, midY: mid)
            bar.track.frame = CGRect(x: x + labelW, y: mid - height / 2, width: barTrackWidth, height: height)
            bar.track.cornerRadius = height / 2
            bar.fill.cornerRadius = height / 2
            bar.fill.position = .zero
            bar.fill.bounds = CGRect(x: 0, y: 0, width: barWidths[i], height: height)
            bar.percent.place(right: x + width, width: pctW, midY: mid)
        }
    }

    // MARK: Showing a sample

    private func show(at: Double, animated: Bool) {
        guard let store else { return }
        shownAt = at
        shownGen = store.buffers.generation
        shownResync = store.resync
        let sample = num.isEmpty ? nil : store.buffers.car(num, at: at)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // The unit follows the speed's width; both move only when the text (or the layout) changes
        if speedValue.set(sample.map { "\(Int($0.speed))" } ?? "–") || !animated {
            speedValue.place(x: 0, baseline: valueBaseline)
            speedUnit.place(x: speedValue.frameWidth + 3, baseline: valueBaseline)
        }
        if gearValue.set(sample.map { $0.gear == 0 ? "N" : "\($0.gear)" } ?? "–") || !animated { gearValue.fit() }
        rpmValue.set(sample.map { String(format: "%.1fk", Double($0.rpm) / 1000) } ?? "–")

        setLights(Self.lit(sample?.rpm ?? 0), animated: animated)
        setBar(0, Double(sample?.throttle ?? 0), animated: animated)
        setBar(1, Double(sample?.brake ?? 0), animated: animated)
        if !traceBox.isHidden { showTrace(store, at: at, animated: animated) }
        CATransaction.commit()
    }

    static func lit(_ rpm: Float) -> Int {
        guard rpm >= lightsFrom else { return 0 }
        let step = (lightsTo - lightsFrom) / Float(lightCount - 1)
        return min(lightCount, 1 + Int((rpm - lightsFrom) / step))
    }

    private func setLights(_ count: Int, animated: Bool) {
        guard count != shownLit else { return }
        let was = shownLit
        shownLit = count
        for (i, l) in lights.enumerated() {
            let on = i < count
            guard was < 0 || on != (i < was) else { continue }
            let to = on ? Self.lightColors[i].cgColor : Self.off.cgColor
            if animated {
                let fade = CABasicAnimation(keyPath: "backgroundColor")
                fade.fromValue = l.presentation()?.backgroundColor ?? l.backgroundColor
                fade.toValue = to
                fade.duration = 0.08
                l.add(fade, forKey: "fade")
            }
            l.backgroundColor = to
            l.shadowOpacity = on ? 0.65 : 0
        }
    }

    private func setBar(_ i: Int, _ percent: Double, animated: Bool) {
        let bar = bars[i]
        let value = min(max(percent, 0), 100)
        bar.percent.set("\(Int(value.rounded()))%")
        let width = (barTrackWidth * CGFloat(value / 100)).rounded()
        guard width != barWidths[i] || !animated else { return }
        barWidths[i] = width
        let from = bar.fill.presentation()?.bounds ?? bar.fill.bounds
        let to = CGRect(x: 0, y: 0, width: width, height: bar.track.bounds.height)
        bar.fill.bounds = to
        guard animated, abs(from.width - width) > 0.5 else {
            bar.fill.removeAnimation(forKey: "glide")
            return
        }
        let glide = CABasicAnimation(keyPath: "bounds")
        glide.fromValue = NSValue(rect: from)
        glide.toValue = NSValue(rect: to)
        glide.duration = Self.barGlide
        glide.timingFunction = CAMediaTimingFunction(name: .linear)
        glide.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        bar.fill.add(glide, forKey: "glide")
    }

    /// The last 20 s of speed (team colour, with a wash under it), throttle and brake, newest on
    /// the right. The paths sit at fixed x for their time; the layer they're on moves left as time
    /// passes, gliding between ticks, so the trace scrolls smoothly.
    private func showTrace(_ store: PitwallStore, at: Double, animated: Bool) {
        let rect = traceRect
        let px = rect.width / CGFloat(TelemetryPanel.traceMs)
        var shift: CGFloat = 0
        if !animated || t0 == 0 || px != pxPerMs {
            t0 = at - TelemetryPanel.traceMs
            pxPerMs = px
        } else if CGFloat(at - t0) * px > rect.width * 6 {
            // Keep coordinates small: move the origin up, and the layer with it
            let next = at - TelemetryPanel.traceMs
            shift = CGFloat(next - t0) * px
            t0 = next
        }

        let history = store.buffers.carHistory(num, from: at - TelemetryPanel.traceMs - 1000, to: at)
        let hasTrace = history.count > 1
        traceNote.layer.isHidden = hasTrace
        let h = rect.height
        func y(_ v: Double) -> CGFloat { h - 3 - CGFloat(min(max(v, 0), 1)) * (h - 6) }
        let speed = CGMutablePath(), throttle = CGMutablePath(), brake = CGMutablePath()
        var first: CGFloat = 0, last: CGFloat = 0
        if hasTrace {
            for (i, s) in history.enumerated() {
                let x = CGFloat(s.t - t0) * px
                let ps = CGPoint(x: x, y: y(Double(s.speed) / 350))
                let pt = CGPoint(x: x, y: y(Double(s.throttle) / 100))
                let pb = CGPoint(x: x, y: y(Double(s.brake) / 100))
                if i == 0 {
                    first = x
                    speed.move(to: ps); throttle.move(to: pt); brake.move(to: pb)
                } else {
                    speed.addLine(to: ps); throttle.addLine(to: pt); brake.addLine(to: pb)
                }
                last = x
            }
        }
        speedLine.path = speed
        throttleLine.path = throttle
        brakeLine.path = brake
        // The wash under the speed line: a gradient over the trace's span, masked to the area
        speedArea.frame = CGRect(x: first, y: 0, width: max(last - first, 0), height: h)
        if hasTrace {
            var shiftBack = CGAffineTransform(translationX: -first, y: 0)
            let area = speed.mutableCopy(using: &shiftBack) ?? CGMutablePath()
            area.addLine(to: CGPoint(x: last - first, y: h))
            area.addLine(to: CGPoint(x: 0, y: h))
            area.closeSubpath()
            speedAreaMask.path = area
        } else {
            speedAreaMask.path = nil
        }

        let target = rect.width - CGFloat(at - t0) * px
        let from = (scroller.presentation()?.position.x ?? scroller.position.x) + shift
        scroller.position = CGPoint(x: target, y: 0)
        guard animated, abs(from - target) > 0.1, abs(from - target) < rect.width else {
            scroller.removeAnimation(forKey: "scroll")
            return
        }
        let scroll = CABasicAnimation(keyPath: "position.x")
        scroll.fromValue = from
        scroll.toValue = target
        scroll.duration = Self.scrollGlide
        scroll.timingFunction = CAMediaTimingFunction(name: .linear)
        scroll.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        scroller.add(scroll, forKey: "scroll")
    }
}

/// A text layer for the gauges, placed by its baseline
private final class GaugeText {
    let layer = CATextLayer()
    private(set) var text = ""
    private let color: NSColor
    private let kern: CGFloat
    var font: NSFont {
        didSet { if font != oldValue { apply() } }
    }

    init(_ font: NSFont, _ color: NSColor, kern: CGFloat = 0, align: CATextLayerAlignmentMode = .left) {
        self.font = font
        self.color = color
        self.kern = kern
        layer.alignmentMode = align
        layer.isWrapped = false
        layer.truncationMode = .none
        layer.contentsScale = 2
    }

    /// Whether the text changed
    @discardableResult
    func set(_ s: String) -> Bool {
        guard s != text else { return false }
        text = s
        apply()
        return true
    }

    private var attributes: [NSAttributedString.Key: Any] { [.font: font, .foregroundColor: color, .kern: kern] }

    private func apply() {
        layer.string = NSAttributedString(string: text, attributes: attributes)
    }

    static func width(_ s: String, _ font: NSFont) -> CGFloat {
        ceil((s as NSString).size(withAttributes: [.font: font]).width)
    }

    private var height: CGFloat { ceil(font.ascender - font.descender + font.leading) + 1 }
    var frameWidth: CGFloat { ceil(NSAttributedString(string: text, attributes: attributes).size().width) }

    /// Left edge at `x`, baseline at `baseline` (y down)
    func place(x: CGFloat, baseline: CGFloat) {
        layer.frame = CGRect(x: x, y: baseline - ceil(font.ascender), width: frameWidth + 2, height: height)
    }

    /// Left edge at `x`, capitals centred on `midY`
    func place(x: CGFloat, midY: CGFloat) {
        place(x: x, baseline: midY + font.capHeight / 2)
    }

    /// Right-aligned in a box `width` wide ending at `right`, capitals centred on `midY`
    func place(right: CGFloat, width: CGFloat, midY: CGFloat) {
        let baseline = midY + font.capHeight / 2
        layer.frame = CGRect(x: right - width, y: baseline - ceil(font.ascender), width: width, height: height)
    }

    func place(centerIn rect: CGRect) {
        let baseline = rect.midY + font.capHeight / 2
        layer.frame = CGRect(x: rect.minX, y: baseline - ceil(font.ascender), width: rect.width, height: height)
    }

    /// Keeps the left edge and baseline, resized to the text
    func fit() {
        layer.frame.size.width = frameWidth + 2
    }
}
