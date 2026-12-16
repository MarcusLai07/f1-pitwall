import Foundation
import Observation

/// The board's state: where the data comes from, the merged topics, the clock and the picked
/// drivers. Sources (Data/LiveSource.swift, Data/ReplaySource.swift) write into it; the views
/// and the map read it. A port of src/data/store.ts.
@MainActor
@Observable
final class PitwallStore {
    /// Drivers picked to compare at once; a fourth pick replaces the earliest
    static let maxSelected = 3

    // Where the data comes from
    var source: SourceKind = .none
    var status: SourceStatus = .idle
    var error: String?
    var session: SessionRef?
    /// The replay's name, length, play state and loading (changes rarely)
    var replay: ReplayInfo?
    /// The replay's playhead (track time, ms), apart from `replay` so only the replay bar
    /// follows it as it moves
    var replayAt: Double = 0
    var feed: FeedInfo?

    /// Topics except Position and CarData (those go to `buffers`). Views don't read this: they
    /// read the snapshots below, which only change when what they show does.
    var state: LiveState = [:] {
        didSet { stateChanged(from: oldValue) }
    }

    // MARK: Snapshots for the views (see Snapshots.swift)

    private(set) var timing = TimingSnapshot()
    /// Newest first
    private(set) var raceControl: [TimingModel.RaceControlMessage] = []
    private(set) var header = HeaderSnapshot()
    /// The car in the lead (first in the tower), for telemetry when no driver is picked
    private(set) var leader: String?
    /// Every car's number in running order, as the tower lists them. Changes only when places do,
    /// so views that only need the order (telemetry's cards) don't redraw on every timing update.
    private(set) var runningOrder: [String] = []
    /// Whether any car data (telemetry) has come in since the source started
    private(set) var hasCarData = false
    /// Each sector's personal bests, fastest first (the sector leaderboard)
    private(set) var sectorBests: [[SectorBest]] = [[], [], []]

    /// Fastest-lap and new-leader banners for the map
    let banners = BannerFeed()

    /// Features that keep their own record of the session hook in here
    init(account: F1Account? = nil) {
        self.account = account ?? F1Account()
        onStateChange { store, jump in store.history.stateChanged(store, jump: jump) }
        onStateChange { store, jump in store.banners.update(store, jump: jump) }
        onStateChange { store, jump in store.progress.update(store, jump: jump) }
        radio.attach(to: self)
    }

    /// Sources call this as car data goes into `buffers`
    func carDataArrived() {
        if !hasCarData { hasCarData = true }
    }

    /// Code that keeps its own record of the session (lap history, pit stops, radio...) hooks in
    /// here. Called after every state change, with `jump` true for a seek or a source switch.
    func onStateChange(_ hook: @escaping @MainActor (PitwallStore, _ jump: Bool) -> Void) {
        hooks.append(hook)
    }
    @ObservationIgnored private var hooks: [@MainActor (PitwallStore, Bool) -> Void] = []

    private func stateChanged(from old: LiveState) {
        func changed(_ topic: String) -> Bool { old[topic] != state[topic] }
        if changed("DriverList") { drivers = Self.parseDrivers(state["DriverList"]) }
        if changed("TimingData") || changed("DriverList") || changed("TimingAppData") || changed("TimingStats") || changed("SessionInfo") {
            let next = TimingSnapshot(rows: TimingModel.rows(state), kind: SessionKind(state["SessionInfo"]), part: state["TimingData"]?["SessionPart"]?.int ?? 0)
            if next != timing { timing = next }
            let first = next.rows.first?.num
            if first != leader { leader = first }
            let order = next.rows.map(\.num)
            if order != runningOrder { runningOrder = order }
        }
        if changed("TimingStats") {
            let next = TimingModel.sectorBests(state)
            if next != sectorBests { sectorBests = next }
        }
        if changed("RaceControlMessages") {
            let next = TimingModel.raceControl(state)
            if next != raceControl { raceControl = next }
        }
        let next = HeaderSnapshot(state, session: session)
        if next != header { header = next }
    }

    private func runHooks(jump: Bool) {
        for hook in hooks { hook(self, jump) }
    }
    var clock: LiveClock?
    /// Bumped on a replay seek or source switch: a jump, not playback (no banners)
    var resync = 0

    /// Racing numbers, most recent first
    var selected: [String] = []

    /// How far behind real time live data is shown, to match a video stream. Seconds.
    var liveDelay: Double = UserDefaults.standard.double(forKey: "liveDelay") {
        didSet { UserDefaults.standard.set(liveDelay, forKey: "liveDelay") }
    }

    let account: F1Account
    /// Team radio: the clips up to the board's time, playback and transcripts (Features/Radio)
    let radio = TeamRadioModel()
    /// The session's laps, pit stops, stints and stewards' cases, and the drawer (Features/History)
    let history = SessionHistory()

    @ObservationIgnored let buffers = TelemetryBuffers()
    /// Where each car is on its lap from the mini-sector times, for the map when F1 sends no positions
    @ObservationIgnored let progress = CarProgress()
    /// "Now" in the source's wall-clock domain: real time when live, the playhead in replay
    @ObservationIgnored var wallNow: () -> Double = { F1Time.nowMs() }
    @ObservationIgnored private var driver: FeedSource?

    // MARK: Clock

    /// Whether the board's time is moving: a replay playing, or live. Anything that animates with
    /// time (map, telemetry) should only tick while this is true.
    var isClockRunning: Bool {
        switch source {
        case .replay: return replay?.playing == true && replay?.loadProgress == nil
        // Between sessions (or after the flag) nothing moves, even though the clock does
        case .live: return status == .connected && clock?.paused != true
        case .none: return false
        }
    }

    /// Current track time (epoch ms): what the board shows
    func trackNow() -> Double {
        guard let clock else { return wallNow() }
        return clock.paused ? clock.trackTime : clock.trackTime + (wallNow() - clock.systemTime)
    }

    // MARK: Topics

    /// Merge changed topics in (live). Unchanged ones aren't touched, so views reading them stay put.
    func commit(_ topics: LiveState, clock: LiveClock?) {
        var next = state
        var changed = false
        for (topic, value) in topics where topic != "Position" && topic != "CarData" {
            if next[topic] != value {
                next[topic] = value
                changed = true
            }
        }
        if changed { state = next }
        if self.clock != clock { self.clock = clock }
        if changed { runHooks(jump: false) }
    }

    /// Replace the whole state (replay frames). `jump` marks a seek rather than playback.
    func replace(_ topics: LiveState, clock: LiveClock?, jump: Bool = false) {
        let changed = state != topics
        if changed { state = topics }
        if self.clock != clock { self.clock = clock }
        if jump { resync += 1 }
        if changed || jump { runHooks(jump: jump) }
    }

    // MARK: Drivers

    /// DriverList, in list order. Kept up to date as `state` changes (the map reads it every frame).
    private(set) var drivers: [Driver] = []

    static func parseDrivers(_ json: JSON?) -> [Driver] {
        guard let list = json?.object else { return [] }
        return list.compactMap { num, d -> Driver? in
            guard let tla = d["Tla"]?.string else { return nil }
            return Driver(
                num: d["RacingNumber"]?.string ?? num,
                tla: tla,
                name: d["FullName"]?.string ?? d["BroadcastName"]?.string ?? tla,
                team: d["TeamName"]?.string ?? "",
                colorHex: d["TeamColour"]?.string ?? "888888",
                line: d["Line"]?.int ?? 99
            )
        }
        .sorted { $0.line < $1.line }
    }

    func driver(_ num: String) -> Driver? { drivers.first { $0.num == num } }

    /// Back to the board's starting state: the leader alone
    func clearSelected() {
        if !selected.isEmpty { selected = [] }
    }

    func toggleSelected(_ num: String) {
        if let i = selected.firstIndex(of: num) {
            selected.remove(at: i)
        } else {
            selected = Array(([num] + selected).prefix(Self.maxSelected))
        }
    }

    // MARK: Sources

    func startLive() {
        stopSource()
        source = .live
        session = nil
        driver = LiveSource(store: self)
    }

    func startReplay(_ session: SessionRef) {
        stopSource()
        source = .replay
        self.session = session
        driver = ReplaySource(store: self, session: session)
    }

    func stopSource() {
        driver?.stop()
        driver = nil
        source = .none
        status = .idle
        error = nil
        replay = nil
        feed = nil
        clock = nil
        state = [:]
        buffers.reset()
        hasCarData = false
        wallNow = { F1Time.nowMs() }
        resync += 1
    }

    func togglePlaying() {
        guard let replay else { return }
        driver?.setPlaying(!replay.playing)
    }

    func seek(to at: Double) { driver?.seek(to: at) }

    func skip(by seconds: Double) {
        guard let replay else { return }
        // In a replay the board's clock is the playhead
        driver?.seek(to: min(max(trackNow() + seconds * 1000, replay.start), replay.end))
    }

    func setSpeed(_ speed: Double) { driver?.setSpeed(speed) }
}
