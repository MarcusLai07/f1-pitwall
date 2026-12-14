import Foundation
import Observation

// The season's schedule, shared by the header (the next session and its countdown), the calendar
// and the title race. Each season is loaded once through `Catalog` (OpenF1, or F1's archive index
// as a fallback) and refreshed every half hour. A port of src/sessions/schedule.ts.

@MainActor
@Observable
final class SeasonSchedule {
    static let shared = SeasonSchedule()

    struct Season: Equatable {
        var meetings: [Meeting]
        var source: CatalogSource
    }

    enum Entry: Equatable {
        case loading
        case failed(String)
        case loaded(Season)

        var season: Season? {
            if case .loaded(let s) = self { return s }
            return nil
        }
    }

    /// The session running now by the schedule, or else the next one to start
    struct NextUp: Equatable {
        var meeting: Meeting
        var session: SessionRef
        /// Running now by the schedule
        var live: Bool
    }

    /// Seasons by year, as loaded
    private(set) var seasons: [Int: Entry] = [:]

    /// The next session on the calendar, this season or (at its end) the next one. Kept current by
    /// a timer that wakes when it changes and at least once a minute; set only when it changes.
    private(set) var next: NextUp?

    /// "Now" for the schedule. Only the renderer moves it, to look at a race weekend.
    @ObservationIgnored var now: () -> Date = { Date() } {
        didSet { updateNext() }
    }

    static let refresh: TimeInterval = 30 * 60
    /// A season that failed to load is tried again after this long
    private static let retry: TimeInterval = 5 * 60

    @ObservationIgnored private var tried: [Int: Date] = [:]
    @ObservationIgnored private var account: F1Account?
    @ObservationIgnored private var clock: Task<Void, Never>?

    /// Starts keeping this season loaded and `next` current. Safe to call again.
    func start(account: F1Account) {
        if self.account == nil { self.account = account }
        guard clock == nil else { return }
        clock = Task { [weak self] in
            while !Task.isCancelled {
                guard let wait = self?.tick() else { return }
                try? await Task.sleep(for: .seconds(wait))
            }
        }
    }

    /// Loads a season unless it's loaded and fresh, loading, or failed a moment ago
    func ensure(_ year: Int) {
        guard let account else { return }
        let entry = seasons[year]
        if entry == .loading { return }
        if let at = tried[year], Date().timeIntervalSince(at) < (entry?.season == nil ? Self.retry : Self.refresh) { return }
        tried[year] = Date()
        if entry?.season == nil { seasons[year] = .loading }
        Task { [weak self] in
            let result: Result<Season, Error>
            do {
                // Off the main thread: Catalog parses the season's JSON
                let s = try await Task.detached { try await Self.load(year, account: account) }.value
                result = .success(Season(meetings: s.meetings, source: s.source))
            } catch {
                result = .failure(error)
            }
            self?.finish(year, result)
        }
    }

    /// Catalog asks OpenF1 for the season's meetings and sessions: two requests, paced with
    /// everything else that asks OpenF1 (a replay loading, say) by its shared limiter
    private nonisolated static func load(_ year: Int, account: F1Account) async throws -> (meetings: [Meeting], source: CatalogSource) {
        let limiter = OpenF1.limiter
        await limiter.acquire()
        await limiter.acquire()
        do {
            let season = try await Catalog.season(year: year, account: account)
            await limiter.release()
            await limiter.release()
            return season
        } catch {
            await limiter.release()
            await limiter.release()
            throw error
        }
    }

    private func finish(_ year: Int, _ result: Result<Season, Error>) {
        switch result {
        case .success(let season):
            if seasons[year] != .loaded(season) { seasons[year] = .loaded(season) }
        case .failure(let error):
            // A failed refresh keeps the schedule it had
            if seasons[year]?.season == nil { seasons[year] = .failed(error.localizedDescription) }
        }
        updateNext()
    }

    /// Keeps this season fresh and `next` current; returns how long to sleep
    private func tick() -> TimeInterval {
        let t = now()
        ensure(Self.year(of: t))
        updateNext()
        guard let next else { return 60 }
        // Wake as the session starts or, once it's on, as it's over
        let edge = next.live
            ? (next.session.end ?? next.session.start ?? t).addingTimeInterval(SessionRef.liveGrace)
            : (next.session.start ?? t)
        return min(60, max(1, edge.timeIntervalSince(t) + 0.5))
    }

    func updateNext() {
        let t = now()
        let year = Self.year(of: t)
        var found: NextUp?
        if let season = seasons[year]?.season {
            found = Self.nextSession(season.meetings, now: t)
            if found == nil {
                // The season's over: look ahead to the next one
                ensure(year + 1)
                found = seasons[year + 1]?.season.flatMap { Self.nextSession($0.meetings, now: t) }
            }
        }
        if found != next { next = found }
    }

    /// The seasons the session picker offers, earliest first: the latest one that's begun, then
    /// the next once its calendar is out (OpenF1 lists a season months ahead, every session upcoming)
    var pickerSeasons: [Int] {
        let (current, next) = seasonsNow()
        return [current] + (next.map { [$0] } ?? [])
    }

    /// The season the calendar shows: the one under way, or once it's over and the next one's
    /// calendar is out, the next
    var calendarSeason: Int {
        let (current, next) = seasonsNow()
        if let next, isOver(current) { return next }
        return current
    }

    /// The latest season that's begun (until this year's first session, last year's), and the one
    /// after it if it's listed yet
    private func seasonsNow() -> (current: Int, next: Int?) {
        let t = now()
        let year = Self.year(of: t)
        let begun = seasons[year]?.season.map { Self.hasBegun($0.meetings, now: t) }
        let current = begun == false ? year - 1 : year
        let listed = seasons[current + 1]?.season.map { !$0.meetings.isEmpty } ?? false
        return (current, listed ? current + 1 : nil)
    }

    private func isOver(_ year: Int) -> Bool {
        let t = now()
        if year < Self.year(of: t) { return true }
        guard let season = seasons[year]?.season else { return false }
        return Self.nextSession(season.meetings, now: t) == nil
    }

    /// Races and sprints still to come in a season, for the title-race maths; nil until it's loaded
    func roundsLeft(in year: Int) -> (races: Int, sprints: Int)? {
        guard let season = seasons[year]?.season else { return nil }
        let t = now()
        var races = 0, sprints = 0
        for m in season.meetings {
            for s in m.sessions {
                guard let start = s.start, start > t else { continue }
                if s.name.caseInsensitiveCompare("Race") == .orderedSame { races += 1 }
                else if s.name.caseInsensitiveCompare("Sprint") == .orderedSame { sprints += 1 }
            }
        }
        return (races, sprints)
    }

    // MARK: Helpers

    /// The session running now by the schedule, or else the next one to start
    nonisolated static func nextSession(_ meetings: [Meeting], now: Date) -> NextUp? {
        for meeting in meetings {
            for session in meeting.sessions {
                let phase = session.phase(now: now)
                if phase != .past { return NextUp(meeting: meeting, session: session, live: phase == .live) }
            }
        }
        return nil
    }

    nonisolated static func year(of date: Date) -> Int { Calendar.current.component(.year, from: date) }

    /// Any of the season's sessions has started
    nonisolated static func hasBegun(_ meetings: [Meeting], now: Date) -> Bool {
        meetings.contains { $0.sessions.contains { $0.phase(now: now) != .upcoming } }
    }

    /// "Practice 1" → "FP1", "Sprint Qualifying" → "Sprint Quali"; Race, Sprint, Qualifying as they are
    nonisolated static func shortName(_ name: String) -> String {
        if name.hasPrefix("Practice "), let n = Int(name.dropFirst(9)) { return "FP\(n)" }
        if name == "Sprint Shootout" { return "Sprint Quali" }
        return name.replacingOccurrences(of: "Qualifying", with: "Quali")
    }
}

extension PitwallStore {
    /// Nothing on the board, or live with no session running: the header looks ahead to the next one
    var isBetweenSessions: Bool {
        source == .none || (source == .live && status != .connected)
    }
}
