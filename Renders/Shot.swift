import AppKit
import SwiftUI

struct ShotError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

/// To stderr, beside the picture's name on stdout
func say(_ message: String) { FileHandle.standardError.write(Data((message + "\n").utf8)) }

/// What can be drawn. The drawer's tabs each have their own; `drawer` is race control.
enum Shot: String {
    case board, map, tower, telemetry, sectors, radio, tyres
    case drawer, investigations, trackLimits, lapTimes, raceTrace
    case brief, championship, calendar

    static let ofTheRace: [Shot] = [.board, .map, .tower, .telemetry, .sectors, .radio, .tyres, .drawer, .investigations, .trackLimits, .lapTimes, .raceTrace]
    /// These show today's standings, calendar and forecasts, so they change from day to day
    static let live: [Shot] = [.brief, .championship, .calendar]

    /// About the size it has on a 1600 × 1000 board; nil for the pop-overs, which size themselves
    private var usualSize: CGSize? {
        switch self {
        case .board: CGSize(width: 1600, height: 1000)
        case .map: CGSize(width: 880, height: 510)
        case .tower: CGSize(width: 690, height: 760)
        case .telemetry: CGSize(width: 515, height: 370)
        case .sectors: CGSize(width: 350, height: 200)
        case .radio: CGSize(width: 350, height: 260)
        case .drawer, .investigations, .trackLimits, .lapTimes, .raceTrace: CGSize(width: 690, height: 320)
        case .brief: CGSize(width: 560, height: 640)
        case .tyres, .championship, .calendar: nil
        }
    }

    @MainActor
    func draw(size: CGSize?) throws -> CGImage {
        let store = PitwallStore(account: F1Account(keychain: false))
        if self != .championship && self != .calendar { try Race.open(in: store) }
        let offscreen = Offscreen(try view(store), size: size ?? usualSize, titled: self == .board)
        try wait(60, for: "\(rawValue)'s data") { try loaded(store) }
        if self == .brief {
            // These go for good as the race gets older: forecasts are kept three months, and the
            // FIA's documents and the tyres are published for the season under way
            let brief = BriefModel.shared(for: store)
            try? wait(10, for: "the tyres") { brief.compounds != nil }
            let without = [brief.weather == .missing ? "weather" : nil, brief.covered ? nil : "FIA documents", brief.compounds == nil ? "tyre compounds" : nil].compactMap { $0 }
            if !without.isEmpty { say("Drawn without the brief's \(without.joined(separator: ", ")): offline, or the race is too old") }
        }
        if self == .board || self == .radio {
            waitForClips(store, first: self == .board ? 5 : 7)
        }
        return try offscreen.image()
    }

    @MainActor
    func view(_ store: PitwallStore) throws -> AnyView {
        switch self {
        case .board: return AnyView(ContentView(store: store))
        case .map: return AnyView(Panel { TrackMapView(store: store) })
        case .tower: return AnyView(TimingTower(store: store))
        case .telemetry: return AnyView(TelemetryPanel(store: store))
        case .sectors: return AnyView(SectorLeaderboard(store: store))
        case .radio: return AnyView(TeamRadioPanel(store: store))
        case .tyres:
            guard let row = store.timing.rows.first(where: { $0.num == store.selected.first }) else { throw ShotError("No car to show the tyres of") }
            return AnyView(TyrePopover(row: row, history: store.history))
        case .drawer: return drawer(.raceControl, store)
        case .investigations: return drawer(.investigations, store)
        case .trackLimits: return drawer(.trackLimits, store)
        case .lapTimes: return drawer(.lapTimes, store)
        case .raceTrace: return drawer(.raceTrace, store)
        case .brief: return AnyView(RaceBriefPanel(store: store))
        case .championship: return AnyView(ChampionshipPanel(account: store.account))
        case .calendar: return AnyView(CalendarPanel(account: store.account))
        }
    }

    @MainActor
    private func drawer(_ tab: DrawerTab, _ store: PitwallStore) -> AnyView {
        store.history.drawer.open(tab)
        return AnyView(DrawerPanel(store: store))
    }

    /// Whether what the panel loads for itself is in: a picture of "Loading…" proves nothing
    @MainActor
    private func loaded(_ store: PitwallStore) throws -> Bool {
        switch self {
        case .brief:
            let brief = BriefModel.shared(for: store)
            if let problem = brief.problem { throw ShotError("The brief didn't load: \(problem)") }
            if brief.strategy == .missing { throw ShotError("The brief's past races didn't load") }
            if brief.stake == .missing { throw ShotError("The brief's standings didn't load") }
            return brief.weather != .loading && brief.strategy != .loading && brief.stake != .loading && brief.weekendLoaded
        case .championship:
            if case .failed(let problem)? = Championship.shared.entry { throw ShotError("The standings didn't load: \(problem)") }
            // Who can still win the title comes from the races left
            guard let standings = Championship.shared.standings else { return false }
            return try season(standings.season)
        case .calendar:
            // Which season it shows depends on whether the next one is out, so on having asked for both
            let schedule = SeasonSchedule.shared
            return try !schedule.seasons.isEmpty && !schedule.seasons.values.contains(.loading) && season(schedule.calendarSeason)
        default:
            return true
        }
    }
}

/// Whether a season's schedule is in
@MainActor
private func season(_ year: Int) throws -> Bool {
    let entry = SeasonSchedule.shared.seasons[year]
    if case .failed(let problem)? = entry { throw ShotError("The \(year) calendar didn't load: \(problem)") }
    return entry?.season != nil
}

/// The race on the board
@MainActor
enum Race {
    private static let session = SessionRef(
        key: 11436, year: 2026, name: "Race", type: "Race", meetingKey: 1302, meetingName: "Abu Dhabi Grand Prix",
        location: "Yas Marina", countryName: "United Arab Emirates", countryCode: "UAE", circuitShortName: "Yas Marina Circuit",
        start: Date(timeIntervalSinceReferenceDate: 818_254_800), end: Date(timeIntervalSinceReferenceDate: 818_262_000), gmtOffset: "04:00:00"
    )

    /// Seconds into the replay. Telemetry loads in windows of 2.5 minutes from the playhead's on,
    /// so this is far enough into one (from 40:00) for the whole trace.
    static let moment = 40 * 60 + 40.0

    /// Loads it and pauses at `moment`, once the cars and their telemetry are there
    static func open(in store: PitwallStore) throws {
        store.startReplay(session)
        try wait(300, for: "the replay") { store.status == .ready || store.status == .error }
        guard let replay = store.replay else { throw ShotError("The replay didn't load: \(store.error ?? "no reason given")") }
        store.seek(to: replay.start + moment * 1000)
        for num in ["16", "44"] { store.toggleSelected(num) }
        let now = store.trackNow()
        try wait(300, for: "the cars") {
            store.replay?.note == nil && store.selected.allSatisfy {
                store.buffers.carHistory($0, from: now - TelemetryPanel.traceMs, to: now).first.map { $0.t < now - TelemetryPanel.traceMs + 2000 } ?? false
            }
        }
    }
}

/// The clips' lengths come from F1 every time; offline, the list is drawn without them
@MainActor
func waitForClips(_ store: PitwallStore, first count: Int) {
    let listed = store.radio.clips.prefix(count)
    do {
        try wait(10, for: "the clips' lengths") { listed.allSatisfy { store.radio.lengths[$0.url] != nil } }
    } catch {
        say("Drawn without some of the radio clips' lengths: offline, or F1 didn't send them")
    }
}

/// Lets the app's own work go on until `done`, or gives up
@MainActor
func wait(_ seconds: Double, for what: String, until done: () throws -> Bool) throws {
    let deadline = Date().addingTimeInterval(seconds)
    while try !done() {
        guard Date() < deadline else { throw ShotError("Gave up on \(what) after \(Int(seconds)) s") }
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    }
}
