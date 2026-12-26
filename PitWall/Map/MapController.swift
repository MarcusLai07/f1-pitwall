import AppKit
import MetalKit
import Observation
import QuartzCore

/// What the SwiftUI overlay shows and sets
@MainActor
@Observable
final class MapOverlay {
    enum ShapeStatus { case waiting, checking, building, ready }
    enum ShapeSource { case stored, aligned, live }

    var names = UserDefaults.standard.bool(forKey: "map:names")
    var follow = false
    var preset: MapCamera.Preset = .top
    var status: ShapeStatus = .waiting
    var source: ShapeSource = .stored
    var hasShape = false
    var hasSectors = false
    var hasZones = false
    /// Race control's last word on 2026 Overtake Mode (nil = it hasn't said)
    var overtakeEnabled: Bool?
    var isRace = false
    /// Cars placed from the timing, F1 sending no positions (signed out of F1 TV)
    var estimated = false
    var unavailable = false // no Metal
}

/// Ties the map to the store: works out the circuit and its shape, places the cars, and drives
/// redraws. The map redraws only while something changes — time moving with cars on screen, a
/// camera gesture or its easing, a resize, a new selection — at most 30 times a second, from a
/// display link that's paused the rest of the time. Ports widgets/TrackMap.tsx and
/// widgets/trackShape.ts.
@MainActor
final class MapController: NSObject, MTKViewDelegate {
    let store: PitwallStore
    let overlay = MapOverlay()
    let renderer: MapRenderer?
    private(set) weak var view: MapMTKView?
    private var camera = MapCamera()
    private var link: CADisplayLink?
    private var lastTick: CFTimeInterval = 0
    private var dirty = true

    // The circuit and how positions map onto it
    private struct Shape {
        var key: String
        var path: TrackPath
        var scene: TrackScene
        var elevation: ElevationSampler
        var geometry: CircuitGeometry?
        /// Raw positions (metres) → geometry units; nil when cars can't be placed (outline only)
        var sim: Similarity?
    }
    private var shape: Shape?
    private var shapeKey: String?
    private var chips: [LabelInstance] = []

    // Derived from the timing, refreshed when the store changes
    private var pitSet = Set<String>()
    private var order: [String: (position: Int, inRange: Bool)] = [:]
    private var overtakeOn = false

    // Per frame, reused
    private var looks: [CarLook] = []
    private var cars: [CarInstance] = []
    private var labels: [LabelInstance] = []
    private var hints: [String: Int] = [:]
    private var lastSignature: SIMD4<Double> = SIMD4(repeating: .nan)

    // Placing cars from the timing when there are no positions (see CarProgress)
    private var layout: MiniSectorLayout?
    private var layoutFor: (key: String, source: MapOverlay.ShapeSource, counts: [Int])?
    /// The circuit's bundled geometry, which starts at the line and has the sector boundaries
    private var storedGeometry: CircuitGeometry?
    /// Ignore F1's positions and place every car from the timing (for trying the estimate on a replay)
    private static let estimateOnly = ProcessInfo.processInfo.environment["PITWALL_ESTIMATE_ONLY"] == "1"
    /// A car's nearest position further than this from the board's time is out of date (live
    /// positions trail the timing by a few seconds)
    private static let staleMs = 10_000.0

    // The pit lane, learned from cars driving through it
    private var pitRun: [String: [Pt]] = [:]
    private var pitLaneSpan = 0.0

    // Checking the stored shape against where cars drive
    private var fitTimer: Timer?
    private var fitSamples: [Pt] = []
    private var fitLast: [String: Pt] = [:]
    private var fitTicks = 0
    private var fitting = false

    init(store: PitwallStore) {
        self.store = store
        renderer = MapRenderer()
        super.init()
        overlay.unavailable = renderer == nil
        observe()
        storeChanged()
    }

    // MARK: View

    func attach(_ view: MapMTKView) {
        self.view = view
        view.delegate = self
        let link = view.displayLink(target: self, selector: #selector(tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 30)
        link.isPaused = true
        link.add(to: .main, forMode: .common)
        self.link = link
        NotificationCenter.default.addObserver(self, selector: #selector(occlusionChanged), name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        invalidate()
    }

    func detach() {
        link?.invalidate()
        link = nil
        fitTimer?.invalidate()
        fitTimer = nil
        NotificationCenter.default.removeObserver(self)
        view = nil
    }

    @objc private func occlusionChanged(_ note: Notification) {
        guard let w = note.object as? NSWindow, w == view?.window else { return }
        if w.occlusionState.contains(.visible) { invalidate() }
    }

    /// Something changed that needs a redraw: wake the display link
    func invalidate() {
        dirty = true
        wake()
    }

    /// Run the display link for at least this long after a wake, so positions that land a
    /// moment after a change (a seek while paused refills the buffers) still get drawn
    private static let grace: CFTimeInterval = 1
    private var awakeUntil: CFTimeInterval = 0

    private func wake() {
        awakeUntil = CACurrentMediaTime() + Self.grace
        guard let link, link.isPaused else { return }
        lastTick = 0
        link.isPaused = false
    }

    private var isVisible: Bool {
        guard let view, let window = view.window, !view.isHiddenOrHasHiddenAncestor else { return false }
        return window.occlusionState.contains(.visible) && view.bounds.width > 1 && view.bounds.height > 1
    }

    @objc private func tick(_ link: CADisplayLink) {
        let now = link.timestamp
        let dt = lastTick == 0 ? 1.0 / 30 : min(now - lastTick, 0.1)
        lastTick = now
        guard isVisible else {
            // Nothing to see: stop until the window shows again (occlusionChanged wakes it)
            link.isPaused = true
            return
        }
        let moving = store.isClockRunning
        let carsMoved = buildCars(learning: moving)
        if overlay.follow, let target = followTarget() {
            camera.track(target)
        }
        let animating = camera.step(dt)
        if dirty || animating || carsMoved {
            view?.draw()
            dirty = false
        }
        if !animating && !moving && !dirty && CACurrentMediaTime() > awakeUntil {
            link.isPaused = true
        }
    }

    // MARK: MTKViewDelegate

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        if let shape, size.height > 0 {
            camera.setAspect(shape.scene.frameSamples, aspect: Double(size.width / size.height))
        }
        invalidate()
    }

    func draw(in view: MTKView) {
        guard let renderer else { return }
        let size = view.drawableSize
        guard size.width > 0, size.height > 0 else { return }
        renderer.draw(in: view, frame: frame(size, scale: size.width / max(view.bounds.width, 1)))
    }

    private func frame(_ size: CGSize, scale: CGFloat) -> MapFrame {
        var frame = MapFrame(
            mvp: camera.viewProjection(aspect: Float(size.width / size.height)) * camera.model,
            viewport: SIMD2(Float(size.width), Float(size.height)),
            scale: Float(scale)
        )
        frame.cars = cars
        frame.labels = labels
        return frame
    }

    /// The map as it stands, at `size` in pixels, for a window that's never on screen: nothing
    /// draws there, or moves the camera to where it's going (Scripts/shot.sh)
    ///
    /// `after`: for a film, the seconds since the last one, so the camera moves as it does on screen.
    /// Without it the camera goes straight to where it's headed.
    func snapshot(_ size: CGSize, scale: CGFloat, after seconds: Double? = nil) -> CGImage? {
        guard let renderer, let shape else { return nil }
        storeChanged()
        let aspect = Double(size.width / size.height)
        if seconds == nil || abs(camera.aspect - aspect) > 1e-3 { camera.setAspect(shape.scene.frameSamples, aspect: aspect) }
        _ = buildCars(learning: false)
        if overlay.follow, let target = followTarget() { camera.track(target) }
        if let seconds {
            _ = camera.step(seconds)
        } else {
            for _ in 0..<300 where !camera.step(0.1) { break }
        }
        return renderer.snapshot(width: Int(size.width), height: Int(size.height), frame: frame(size, scale: scale), background: .zero)
    }

    // MARK: Store

    private func observe() {
        withObservationTracking {
            _ = store.isClockRunning
            _ = store.selected
            _ = store.drivers
            _ = store.session
            _ = store.source
            _ = store.state
            _ = store.resync
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.storeChanged()
                self.observe()
            }
        }
    }

    private func storeChanged() {
        refreshShape()
        refreshDerived()
        ensureAtlas()
        if store.isClockRunning { startFitWatchIfNeeded() }
        // No forced redraw: the next tick redraws only if a car's place or look actually changed
        wake()
    }

    /// Pit status, race order and Overtake Mode, from the timing and race control
    private func refreshDerived() {
        let state = store.state
        pitSet.removeAll(keepingCapacity: true)
        order.removeAll(keepingCapacity: true)
        if let lines = state["TimingData"]?["Lines"]?.object {
            for (num, l) in lines {
                let inPit = l["InPit"]?.bool == true || l["PitOut"]?.bool == true
                if inPit { pitSet.insert(num) }
                let pos = l["Position"]?.int ?? l["Line"]?.int ?? 99
                let gap = intervalSeconds(l["IntervalToPositionAhead"]?["Value"]?.string)
                let running = !inPit && l["Retired"]?.bool != true && l["Stopped"]?.bool != true
                order[num] = (pos, pos > 1 && running && gap.map { $0 > 0 && $0 < 1 } == true)
            }
        }
        var enabled: Bool?
        for m in (state["RaceControlMessages"]?["Messages"]?.list ?? []).reversed() {
            let msg = m["Message"]?.string?.uppercased() ?? ""
            if msg.contains("OVERTAKE ENABLED") { enabled = true; break }
            if msg.contains("OVERTAKE DISABLED") { enabled = false; break }
        }
        let isRace = state["SessionInfo"]?["Type"]?.string == "Race"
        if overlay.overtakeEnabled != enabled { overlay.overtakeEnabled = enabled }
        if overlay.isRace != isRace { overlay.isRace = isRace }
        overtakeOn = isRace && enabled == true
    }

    private func intervalSeconds(_ s: String?) -> Double? {
        guard let s else { return nil }
        return Double(s.replacingOccurrences(of: "+", with: ""))
    }

    // MARK: Circuit and shape

    /// The circuit the store's session is at, and the key its learned fixes are kept under
    private func currentCircuit() -> (id: String?, key: String)? {
        guard store.source != .none else { return nil }
        let info = store.state["SessionInfo"]
        let meeting = info?["Meeting"]
        let short = meeting?["Circuit"]?["ShortName"]?.string ?? store.session?.circuitShortName
        let location = meeting?["Location"]?.string ?? store.session?.location
        let name = meeting?["Name"]?.string ?? store.session?.meetingName
        guard short != nil || location != nil || name != nil else { return nil }
        let id = Circuits.id(shortName: short, location: location, meetingName: name)
        var year = store.session?.year
        if year == nil, let path = info?["Path"]?.string { year = Int(path.prefix(4)) }
        if year == nil, let start = info?["StartDate"]?.string { year = Int(start.prefix(4)) }
        let key = "\(id ?? short ?? name ?? "unknown"):\(year.map(String.init) ?? "")"
        return (id, key)
    }

    private func refreshShape() {
        let circuit = currentCircuit()
        guard circuit?.key != shapeKey else { return }
        shapeKey = circuit?.key
        resetLearning()
        guard let circuit else {
            setShape(nil, info: nil)
            overlay.status = .waiting
            return
        }
        let info = circuit.id.flatMap(Circuits.info)
        let stored = circuit.id.flatMap(Circuits.geometry)
        storedGeometry = stored
        switch TrackFix.load(circuit.key) {
        case .live(let g)?:
            setShape(makeShape(key: circuit.key, geometry: g, sim: nil), info: nil)
            overlay.source = .live
            overlay.status = .ready
        case .aligned(let sim)? where stored != nil:
            setShape(makeShape(key: circuit.key, geometry: stored!, sim: sim), info: info)
            overlay.source = .aligned
            overlay.status = .ready
        default:
            if let stored {
                setShape(makeShape(key: circuit.key, geometry: stored, sim: nil), info: info)
                overlay.source = .stored
                overlay.status = .checking
            } else if let d = info?.svg?.path, let pts = TrackPath.controlPoints(fromSVG: d) {
                // An outline only: the track draws, cars wait for a shape built from live positions
                let path = TrackPath(controlPoints: pts)
                let scene = TrackScene(path: path, metersPerUnit: MapConst.fallbackMetersPerUnit, sectors: nil, zones: [],
                                       corners: (info?.corners ?? []).map { (String($0.number), $0.position / 100) })
                setShape(Shape(key: circuit.key, path: path, scene: scene, elevation: ElevationSampler(path: path), geometry: nil, sim: nil), info: info)
                overlay.source = .live
                overlay.status = .building
            } else {
                setShape(nil, info: nil)
                overlay.status = .building
            }
        }
    }

    private func makeShape(key: String, geometry g: CircuitGeometry, sim: Similarity?) -> Shape {
        let path = TrackPath(controlPoints: TrackPath.controlPoints(from: g))
        let corners = g.corners.map { ($0.label, $0.frac) }
        let scene = TrackScene(path: path, metersPerUnit: g.transform.metersPerUnit, sectors: g.sectors, zones: g.overtakeZones ?? [], corners: corners)
        return Shape(key: key, path: path, scene: scene, elevation: ElevationSampler(path: path), geometry: g, sim: sim ?? .baked(g.transform))
    }

    private func setShape(_ s: Shape?, info: CircuitInfo?) {
        shape = s
        hints.removeAll()
        overlay.hasShape = s != nil
        overlay.hasSectors = (s?.geometry?.sectors?.count ?? 0) >= 2
        overlay.hasZones = !(s?.geometry?.overtakeZones?.isEmpty ?? true)
        if let s {
            renderer?.setScene(s.scene)
            if let view, view.drawableSize.height > 0 {
                camera.setAspect(s.scene.frameSamples, aspect: Double(view.drawableSize.width / view.drawableSize.height))
            } else {
                camera.setAspect(s.scene.frameSamples, aspect: camera.aspect)
            }
            camera.reset(s.scene.frameSamples)
            camera.phi.jump(camera.phi.target)
            camera.r.jump(camera.r.target)
            camera.tx.jump(camera.tx.target)
            camera.tz.jump(camera.tz.target)
        } else {
            renderer?.clearScene()
        }
        ensureAtlas()
        buildChips()
        lastSignature = SIMD4(repeating: .nan)
        invalidate()
    }

    private func resetLearning() {
        pitRun.removeAll()
        pitLaneSpan = 0
        fitTimer?.invalidate()
        fitTimer = nil
        fitSamples.removeAll()
        fitLast.removeAll()
        fitTicks = 0
    }

    // MARK: Learning the shape from live positions

    private func startFitWatchIfNeeded() {
        guard fitTimer == nil, overlay.status == .checking || overlay.status == .building, shapeKey != nil else { return }
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.fitTick() }
        }
        t.tolerance = 0.2
        RunLoop.main.add(t, forMode: .common)
        fitTimer = t
    }

    private func fitTick() {
        guard store.isClockRunning, !fitting, let key = shapeKey else { return }
        fitTicks += 1
        if overlay.status == .checking, let g = shape?.geometry {
            let at = store.trackNow()
            for d in store.drivers {
                guard let p = store.buffers.position(of: d.num, at: at), p.onTrack, p.x != 0 || p.y != 0 else { continue }
                let pt = Pt(Double(p.x) / 10, Double(p.y) / 10)
                if let prev = fitLast[d.num], simd_distance(prev, pt) < TrackFit.movedM { continue }
                fitLast[d.num] = pt
                fitSamples.append(pt)
            }
            let meters = g.transform.metersPerUnit
            let track = g.pts.map { Pt($0[0], $0[1]) }
            let baked = Similarity.baked(g.transform)
            if fitSamples.count >= TrackFit.checkAfter && fitSamples.count < TrackFit.fitAfter {
                if TrackFit.alignmentError(baked, Array(fitSamples.suffix(400)), track) * meters < TrackFit.goodM {
                    overlay.status = .ready
                    stopFitWatch()
                    return
                }
            }
            if fitSamples.count >= TrackFit.fitAfter {
                fitting = true
                let samples = Array(fitSamples.suffix(1200))
                Task.detached(priority: .utility) { [weak self] in
                    let fit = TrackFit.fit(samples, track, baked: baked)
                    await self?.applyFit(fit, key: key, meters: meters)
                }
            }
        }
        if overlay.status == .building, fitTicks % 3 == 0 {
            // Longest traces first: they're the likeliest to hold a clean lap
            let candidates = store.buffers.traces.sorted { $0.value.count > $1.value.count }.prefix(6)
            for (_, trace) in candidates {
                let m = trace.map { SIMD3(Double($0.x) / 10, Double($0.y) / 10, Double($0.z) / 10) }
                if let g = TrackFit.buildGeometry(id: "live:\(key)", trace: m) {
                    TrackFix.live(g).save(key)
                    setShape(makeShape(key: key, geometry: g, sim: nil), info: nil)
                    overlay.source = .live
                    overlay.status = .ready
                    stopFitWatch()
                    return
                }
            }
        }
    }

    /// The background fit's result, back on the main actor
    private func applyFit(_ fit: (sim: Similarity, error: Double), key: String, meters: Double) {
        fitting = false
        guard shapeKey == key else { return }
        if fit.error * meters < TrackFit.goodM {
            TrackFix.aligned(fit.sim).save(key)
            shape?.sim = fit.sim
            overlay.source = .aligned
            overlay.status = .ready
            stopFitWatch()
            invalidate()
        } else {
            // No rotation or shift fits: a different layout. Build it from a live lap.
            overlay.status = .building
            invalidate()
        }
    }

    private func stopFitWatch() {
        fitTimer?.invalidate()
        fitTimer = nil
    }

    // MARK: Text

    private func ensureAtlas() {
        guard let renderer else { return }
        var keys: [LabelAtlas.Key] = []
        for d in store.drivers {
            keys.append(.init(text: d.num, style: .number))
            keys.append(.init(text: d.tla, style: .label))
        }
        for c in shape?.scene.corners ?? [] { keys.append(.init(text: c.label, style: .label)) }
        if renderer.atlas.ensure(keys, device: renderer.device, queue: renderer.queue) {
            buildChips()
            lastSignature = SIMD4(repeating: .nan)
        }
    }

    /// Corner numbers, as small chips over the track
    private func buildChips() {
        chips.removeAll()
        guard let renderer, let shape else { return }
        for c in shape.scene.corners {
            guard let cell = renderer.atlas.cell(c.label, .label) else { continue }
            chips.append(LabelInstance(
                pos: SIMD4(c.world, 1),
                layout: SIMD4(0, 9, Float(cell.index), cell.width),
                text: SIMD4(0.93, 0.93, 0.95, 1),
                bg: SIMD4(0.035, 0.035, 0.05, 0.85),
                border: SIMD4(0.24, 0.24, 0.29, 1),
                extra: SIMD4(0.9, 0, 0, 0)
            ))
        }
    }

    // MARK: Cars

    /// Places every car at the current track time. Returns true if anything moved since last frame.
    private func buildCars(learning: Bool) -> Bool {
        looks.removeAll(keepingCapacity: true)
        var estimated = false
        if let shape, overlay.status != .building {
            let at = store.trackNow()
            let names = overlay.names
            let layout = estimateLayout(shape)
            for d in store.drivers {
                var real = Self.estimateOnly ? nil : store.buffers.position(of: d.num, at: at)
                if let p = real, p.x == 0 && p.y == 0 { real = nil }
                var world: SIMD3<Float>?
                var inPit = pitSet.contains(d.num)
                // No position from F1 for this moment (signed out, a replay's still loading, a gap
                // in the feed): placed from the mini-sector times instead
                if real.map({ abs($0.t - at) > Self.staleMs }) ?? true, let layout,
                   let e = store.progress.place(d.num, at: at, layout), let w = estimatedWorld(e.fraction, shape, d.num) {
                    world = w
                    inPit = inPit || e.inPit
                    estimated = true
                } else if let p = real, let sim = shape.sim {
                    let n = sim.apply(Double(p.x) / 10, Double(p.y) / 10)
                    let x = Float(n.x), z = Float(-n.y)
                    var hint = hints[d.num] ?? -1
                    let y = shape.elevation.elevation(x: x, z: z, hint: &hint) + 0.0015
                    hints[d.num] = hint
                    if learning { learnPitLane(d.num, inPit: inPit, at: n) }
                    world = SIMD3(x, y, z)
                    inPit = inPit || !p.onTrack
                }
                guard let world else { continue }
                let o = order[d.num]
                looks.append(CarLook(
                    num: d.num, tla: d.tla, rgb: d.rgb, world: world,
                    position: o?.position ?? 99,
                    inPit: inPit,
                    selected: store.selected.contains(d.num),
                    overtake: overtakeOn && o?.inRange == true,
                    named: names
                ))
            }
        }
        if overlay.estimated != estimated { overlay.estimated = estimated }
        // Painted in order: unselected under selected, the leader on top of each group
        for i in 1..<max(1, looks.count) {
            var j = i
            let item = looks[i]
            while j > 0 && Self.drawsAfter(looks[j - 1], item) {
                looks[j] = looks[j - 1]
                j -= 1
            }
            looks[j] = item
        }

        var sig = SIMD4<Double>(Double(looks.count), 0, 0, 0)
        cars.removeAll(keepingCapacity: true)
        labels.removeAll(keepingCapacity: true)
        labels.append(contentsOf: chips)
        guard let atlas = renderer?.atlas else { return false }
        for (i, c) in looks.enumerated() {
            let w = Double(i + 1)
            sig.y += Double(c.world.x) * w
            sig.z += Double(c.world.z) * w
            sig.w += (c.selected ? 1 : 0) * w + (c.inPit ? 2 : 0) + (c.overtake ? 4 : 0) + (c.named ? 8 : 0) + Double(c.position) * 0.001
            let size = c.selected ? CarLook.dotSelectedPt : c.inPit ? CarLook.dotPitPt : CarLook.dotPt
            let font: Float = c.inPit ? 7.5 : c.selected ? 10.5 : 9
            let alpha: Float = c.inPit ? 0.45 : 1
            let numCell = atlas.cell(c.num, .number)?.index ?? -1
            // Names beside the dots for selected drivers, or everyone with "names" on
            let tag = c.named || c.selected ? atlas.cell(c.tla, .label) : nil
            cars.append(CarInstance(
                pos: SIMD4(c.world, size),
                color: SIMD4(c.rgb, alpha),
                flags: SIMD4(c.selected ? 1 : 0, c.overtake ? 1 : 0, c.isLightColor ? 1 : 0, Float(numCell)),
                text: SIMD4(font, Float(tag?.index ?? -1), tag?.width ?? 0, 9)
            ))
        }
        let moved = !(sig == lastSignature)
        lastSignature = sig
        return moved
    }

    /// Where the mini-sectors are, as lap fractions of the bundled geometry, when cars can be
    /// placed from the timing
    private func estimateLayout(_ shape: Shape) -> MiniSectorLayout? {
        // A shape built from a live lap starts wherever that lap did: go by the bundled one
        guard let g = overlay.source == .live ? storedGeometry : shape.geometry else { return nil }
        let counts = store.progress.counts
        if let f = layoutFor, f.key == shape.key, f.source == overlay.source, f.counts == counts { return layout }
        layoutFor = (shape.key, overlay.source, counts)
        layout = MiniSectorLayout(counts: counts, sectors: g.sectors, lapMeters: g.len * 1000)
        return layout
    }

    /// A lap fraction of the bundled geometry on the map. A shape built from a live lap is
    /// reached through F1's coordinates, as positions are.
    private func estimatedWorld(_ f: Double, _ shape: Shape, _ num: String) -> SIMD3<Float>? {
        guard overlay.source == .live else {
            let p = shape.path.point(at: f)
            return SIMD3(p.x, p.y + 0.0015, p.z)
        }
        guard let g = storedGeometry, let sim = shape.sim, g.pts.count > 1 else { return nil }
        let u = (f - f.rounded(.down)) * Double(g.pts.count)
        let i = Int(u) % g.pts.count, j = (i + 1) % g.pts.count, w = u - u.rounded(.down)
        let raw = Similarity.baked(g.transform).inverse(
            g.pts[i][0] + (g.pts[j][0] - g.pts[i][0]) * w,
            g.pts[i][1] + (g.pts[j][1] - g.pts[i][1]) * w
        )
        let n = sim.apply(raw.x, raw.y)
        let x = Float(n.x), z = Float(-n.y)
        var hint = hints[num] ?? -1
        let y = shape.elevation.elevation(x: x, z: z, hint: &hint) + 0.0015
        hints[num] = hint
        return SIMD3(x, y, z)
    }

    private static func drawsAfter(_ a: CarLook, _ b: CarLook) -> Bool {
        if a.selected != b.selected { return a.selected }
        return a.position < b.position
    }

    private func learnPitLane(_ num: String, inPit: Bool, at n: Pt) {
        if inPit {
            if let last = pitRun[num]?.last, simd_distance(last, n) <= 0.004 { return }
            pitRun[num, default: []].append(n)
        } else if let run = pitRun.removeValue(forKey: num) {
            // A full transit (not a parked blip) that's longer than the lane drawn so far
            let span = zip(run, run.dropFirst()).reduce(0) { $0 + simd_distance($1.0, $1.1) }
            guard run.count >= 8, span > max(0.15, pitLaneSpan), let shape else { return }
            pitLaneSpan = span
            var hint = -1
            let pts: [SIMD3<Float>] = run.indices.map { i in
                let a = run[max(0, i - 1)], b = run[i], c = run[min(run.count - 1, i + 1)]
                let p = (i == 0 || i == run.count - 1) ? b : (a + b + c) / 3
                let x = Float(p.x), z = Float(-p.y)
                return SIMD3(x, shape.elevation.elevation(x: x, z: z, hint: &hint) + 0.004, z)
            }
            renderer?.setPitLane(TrackScene.pitLane(pts))
            invalidate()
        }
    }

    /// The followed car (most recently selected) in world x/z, after the map's rotation
    private func followTarget() -> SIMD2<Double>? {
        guard let num = store.selected.first, let c = looks.first(where: { $0.num == num }) else { return nil }
        let a = camera.yaw.value
        let x = Double(c.world.x), z = Double(c.world.z)
        return SIMD2(x * cos(a) + z * sin(a), -x * sin(a) + z * cos(a))
    }

    // MARK: Controls

    func toggleNames() {
        overlay.names.toggle()
        UserDefaults.standard.set(overlay.names, forKey: "map:names")
        invalidate()
    }

    func toggleFollow() {
        overlay.follow.toggle()
        if overlay.follow {
            camera.following = true
            camera.zoomTo(MapCamera.followZoom)
        } else {
            camera.stopFollowing()
            camera.zoomTo(overlay.preset.r)
        }
        invalidate()
    }

    func setPreset(_ p: MapCamera.Preset) {
        overlay.preset = p
        camera.setPreset(p)
        invalidate()
    }

    func fit() {
        overlay.preset = .top
        if overlay.follow {
            overlay.follow = false
            camera.following = false
        }
        if let shape { camera.reset(shape.scene.frameSamples) }
        invalidate()
    }

    func zoom(by delta: Double) {
        camera.zoomBy(delta)
        invalidate()
    }

    func pan(dx: Double, dy: Double) {
        camera.pan(dx: dx, dy: dy, viewHeight: Double(view?.bounds.height ?? 1))
        invalidate()
    }

    func rotate(dx: Double, dy: Double) {
        camera.rotate(dx: dx, dy: dy)
        invalidate()
    }

    func wheel(deltaY: Double) {
        camera.wheel(deltaY: deltaY)
        invalidate()
    }

    func magnify(_ m: Double) {
        camera.magnify(m)
        invalidate()
    }

    func turn(_ radians: Double) {
        camera.turn(radians)
        invalidate()
    }
}
