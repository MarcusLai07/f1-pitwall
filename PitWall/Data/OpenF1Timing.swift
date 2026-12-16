import Foundation

// A replay's timing from OpenF1, for watching past sessions without an F1 TV account. OpenF1's
// tables (laps with sector and mini-sector results, positions, gaps, stints, pit stops, race
// control, weather) are turned back into the F1 topics the board reads (TimingData, DriverList,
// TimingAppData, RaceControlMessages...), as timed patches in the half-second frames F1's archive
// gives. Coarser than the archive in places: gaps come every few seconds, mini-sectors are spread
// evenly through each sector, and a pit stop's moments are worked out from its lane time.

enum OpenF1Timing {
    struct Built: @unchecked Sendable {
        let rec: Recording
        let plan: OpenF1Plan
    }

    /// Downloads a session's timing tables (a dozen requests) and builds its frames.
    /// Runs off the main actor; `progress` gets 0...1.
    static func load(session: SessionRef, progress: @escaping @Sendable (Double) -> Void) async throws -> Built {
        let key = session.key
        let isRace = session.type == "Race"
        var jobs: [(name: String, table: String, filters: [String], weight: Double)] = [
            ("drivers", "drivers", [], 1), ("laps", "laps", [], 3), ("position", "position", [], 1),
            ("stints", "stints", [], 1), ("pit", "pit", [], 1), ("race_control", "race_control", [], 1),
            ("weather", "weather", [], 1), ("session_result", "session_result", [], 1),
            ("team_radio", "team_radio", [], 1),
        ]
        if isRace {
            // The biggest table: in three parts, so they load side by side
            if let s = session.start, let e = session.end {
                let lo = s.timeIntervalSince1970 * 1000 - 15 * 60_000
                let hi = e.timeIntervalSince1970 * 1000 + 60 * 60_000
                let third = (hi - lo) / 3
                for i in 0..<3 {
                    jobs.append(("intervals\(i)", "intervals", [OpenF1.from(lo + third * Double(i)), OpenF1.to(lo + third * Double(i + 1))], 3))
                }
            } else {
                jobs.append(("intervals0", "intervals", [], 9))
            }
        }
        let settled = session.end.map { OpenF1.isSettled(end: $0.timeIntervalSince1970 * 1000) } ?? false
        let total = jobs.reduce(0) { $0 + $1.weight }
        var data: [String: Data] = [:]
        var done = 0.0
        progress(0.02)
        try await withThrowingTaskGroup(of: (String, Data, Double).self) { group in
            for job in jobs {
                group.addTask { (job.name, try await OpenF1.get(job.table, session: key, job.filters, keep: settled), job.weight) }
            }
            for try await (name, d, w) in group {
                data[name] = d
                done += w
                progress(0.9 * done / total)
            }
        }
        try Task.checkCancellation()
        let built = try build(session: session, tables: data.mapValues(OpenF1.rows))
        progress(1)
        return built
    }

    /// A session's frames from its tables' rows
    static func build(session: SessionRef, tables: [String: [[String: Any]]]) throws -> Built {
        var builder = Builder(session: session, tables: tables)
        return try builder.build()
    }
}

// MARK: - Building the frames

private typealias Row = [String: Any]

private extension Dictionary where Key == String, Value == Any {
    func num(_ k: String) -> Double? { (self[k] as? NSNumber)?.doubleValue }
    func int(_ k: String) -> Int? { (self[k] as? NSNumber)?.intValue }
    func str(_ k: String) -> String? { self[k] as? String }
    func bool(_ k: String) -> Bool { (self[k] as? NSNumber)?.boolValue ?? false }
    var time: Double? { str("date").flatMap(OpenF1.ms) }
    var driver: String? { int("driver_number").map(String.init) }
}

private struct Builder {
    let session: SessionRef
    let tables: [String: [Row]]

    /// Patches, serialized as they're made (as dictionaries, a race's 60k would take far more)
    private struct Pending {
        var at: Double
        var seq: Int32
        var topic: Int32
        var lo: Int32
        var hi: Int32
    }
    private var pending: [Pending] = []
    private var bodies = Array(repeating: Data(), count: Archive.topics.count)

    init(session: SessionRef, tables: [String: [Row]]) {
        self.session = session
        self.tables = tables
    }

    private mutating func emit(_ at: Double, _ topic: String, _ patch: Any) {
        guard let ti = Archive.topics.firstIndex(of: topic),
              let d = autoreleasepool(invoking: { try? JSONSerialization.data(withJSONObject: patch) }) else { return }
        let lo = bodies[ti].count
        bodies[ti].append(d)
        pending.append(Pending(at: at, seq: Int32(pending.count), topic: Int32(ti), lo: Int32(lo), hi: Int32(bodies[ti].count)))
    }

    private mutating func line(_ at: Double, _ num: String, _ fields: [String: Any]) {
        emit(at, "TimingData", ["Lines": [num: fields]])
    }

    /// One lap of one car, with its moments worked out
    private struct Lap {
        var num: String
        var n: Int
        var start: Double?
        var duration: Double?
        var sectors: [Double?]
        var segments: [[Int]]
        var pitOut: Bool
        var end: Double? { start.flatMap { s in duration.map { s + $0 * 1000 } } }
    }

    /// A sector or lap result, or a qualifying knockout, in time order
    private struct Result {
        enum Kind { case sector(Int), lap, knockout }
        var at: Double
        var kind: Kind
        var num: String = ""
        var seconds: Double = 0
        var lap: Int = 0
        var part: Int = 1
    }

    mutating func build() throws -> OpenF1Timing.Built {
        // Local copies: closures below can't capture a mutating self
        let tables = self.tables, session = self.session
        let isRace = session.type == "Race"
        let isQuali = session.type == "Qualifying"
        let rows = { (name: String) in tables[name] ?? [] }
        let timed = { (list: [Row]) -> [(Double, Row)] in list.compactMap { r in r.time.map { ($0, r) } }.sorted { $0.0 < $1.0 } }

        var info: [String: Row] = [:]
        for d in rows("drivers") { if let n = d.driver { info[n] = d } }
        let rc = timed(rows("race_control"))
        let positions = timed(rows("position"))
        let intervals = timed((0..<3).flatMap { rows("intervals\($0)") })
        let weather = timed(rows("weather"))
        let pits = timed(rows("pit"))
        let classification = rows("session_result")

        // Laps per car, with missing starts filled from the lap before
        var laps: [String: [Lap]] = [:]
        for r in rows("laps") {
            guard let num = r.driver, let n = r.int("lap_number") else { continue }
            if info[num] == nil { info[num] = ["driver_number": Int(num) ?? 0] }
            let segs = (1...3).map { k in ((r["segments_sector_\(k)"] as? [Any]) ?? []).map { ($0 as? NSNumber)?.intValue ?? 0 } }
            laps[num, default: []].append(Lap(
                num: num, n: n, start: r.str("date_start").flatMap(OpenF1.ms), duration: r.num("lap_duration"),
                sectors: (1...3).map { r.num("duration_sector_\($0)") }, segments: segs, pitOut: r.bool("is_pit_out_lap")))
        }
        for num in Array(laps.keys) {
            laps[num]!.sort { $0.n < $1.n }
            for i in laps[num]!.indices.dropFirst() where laps[num]![i].start == nil {
                laps[num]![i].start = laps[num]![i - 1].end
            }
        }
        let allLaps = laps.values.flatMap { $0 }
        guard !allLaps.isEmpty || !positions.isEmpty else { throw OpenF1.Failure.empty }

        // When things happened
        let schedStart = session.start.map { $0.timeIntervalSince1970 * 1000 } ?? allLaps.compactMap(\.start).min() ?? rc.first?.0 ?? 0
        let schedEnd = session.end.map { $0.timeIntervalSince1970 * 1000 } ?? schedStart + 3_600_000
        let started = rc.first { $0.1.str("category") == "SessionStatus" && ($0.1.str("message") ?? "").contains("STARTED") }?.0
            ?? allLaps.compactMap(\.start).min() ?? schedStart
        let finished = rc.last { $0.1.str("category") == "SessionStatus" && ($0.1.str("message") ?? "").contains("FINISHED") }?.0
        let lastLapEnd = allLaps.compactMap(\.end).max()
        let recStart = isRace ? started - 240_000 : min(schedStart, started) - 60_000
        var recEnd = max(finished ?? 0, lastLapEnd ?? 0)
        if !isRace { recEnd = max(recEnd, schedEnd) }
        if recEnd <= recStart { recEnd = schedEnd }
        recEnd += isRace ? 180_000 : 60_000
        let at = { (t: Double) in max(recStart, t) }

        // Grid order: positions before the start (or the first ones), then the result, then numbers
        var startPos: [String: Int] = [:]
        for (t, r) in positions where t < (isRace ? started : recStart + 120_000) {
            if let n = r.driver, let p = r.int("position") { startPos[n] = p }
        }
        for r in classification {
            if let n = r.driver, startPos[n] == nil, let p = r.int("position") { startPos[n] = 100 + p }
        }
        let nums = info.keys.sorted { (startPos[$0] ?? 999, Int($0) ?? 0) < (startPos[$1] ?? 999, Int($1) ?? 0) }
        guard !nums.isEmpty else { throw OpenF1.Failure.empty }

        // Mini-sectors per sector: the usual count
        let segCount = (0..<3).map { k -> Int in
            var counts: [Int: Int] = [:]
            for l in allLaps where !l.segments[k].isEmpty { counts[l.segments[k].count, default: 0] += 1 }
            return counts.max { $0.value < $1.value }?.key ?? 0
        }

        // MARK: The session as it stood at the start
        let gmt = session.gmtOffset ?? "00:00:00"
        let local = { (t: Double) in String(OpenF1.iso(t + Decode.gmtOffset(gmt)).prefix(19)) }
        var meeting: [String: Any] = ["Name": session.meetingName, "Location": session.location]
        if let s = session.circuitShortName { meeting["Circuit"] = ["ShortName": s] }
        if let c = session.countryName { meeting["Country"] = ["Name": c, "Code": session.countryCode ?? ""] }
        emit(recStart, "SessionInfo", [
            "Meeting": meeting, "Name": session.name, "Type": session.type, "Key": session.key,
            "StartDate": local(schedStart), "EndDate": local(schedEnd), "GmtOffset": gmt,
        ])
        var drivers: [String: Any] = [:]
        var lines: [String: Any] = [:]
        var app: [String: Any] = [:]
        var stats: [String: Any] = [:]
        for (i, num) in nums.enumerated() {
            let d = info[num] ?? [:]
            let tla = d.str("name_acronym") ?? num
            drivers[num] = [
                "RacingNumber": num, "Tla": tla, "Line": i + 1,
                "BroadcastName": d.str("broadcast_name") ?? tla, "FullName": d.str("full_name") ?? tla,
                "TeamName": d.str("team_name") ?? "", "TeamColour": d.str("team_colour") ?? "888888",
            ]
            var l: [String: Any] = [
                "Line": i + 1, "Position": "\(i + 1)", "ShowPosition": true, "NumberOfLaps": 0, "NumberOfPitStops": 0,
                "InPit": !isRace, "PitOut": false, "Retired": false, "KnockedOut": false,
                "Sectors": segCount.map { ["Value": "", "Segments": Array(repeating: ["Status": 0], count: $0)] as [String: Any] },
                "LastLapTime": ["Value": ""], "BestLapTime": ["Value": ""],
                "GapToLeader": "", "IntervalToPositionAhead": ["Value": ""],
            ]
            if isQuali {
                l["BestLapTimes"] = Array(repeating: ["Value": ""], count: 3)
                l["Stats"] = Array(repeating: ["TimeDiffToFastest": "", "TimeDiffToPositionAhead": ""], count: 3)
            }
            lines[num] = l
            app[num] = isRace ? ["GridPos": "\(i + 1)", "Stints": [Any]()] : ["Stints": [Any]()]
            stats[num] = ["PersonalBestLapTime": ["Position": 0]]
        }
        emit(recStart, "DriverList", drivers)
        emit(recStart, "TimingData", ["Lines": lines, "SessionPart": isQuali ? 1 : 0])
        emit(recStart, "TimingAppData", ["Lines": app])
        emit(recStart, "TimingStats", ["Lines": stats])
        emit(recStart, "TrackStatus", ["Status": "1", "Message": "AllClear"])
        emit(recStart, "SessionStatus", ["Status": "Inactive"])
        emit(started, "SessionStatus", ["Status": "Started"])
        if let finished { emit(finished, "SessionStatus", ["Status": "Finished"]) }
        emit(recStart, "RaceControlMessages", ["Messages": [Any]()])

        let totalLaps = classification.compactMap { $0.int("number_of_laps") }.max() ?? allLaps.map(\.n).max() ?? 0
        if isRace {
            emit(recStart, "LapCount", ["CurrentLap": 1, "TotalLaps": totalLaps])
            var current = 1
            for l in allLaps.filter({ $0.start != nil }).sorted(by: { $0.start! < $1.start! }) where l.n > current && l.n <= totalLaps {
                current = l.n
                emit(at(l.start!), "LapCount", ["CurrentLap": current])
            }
        }

        // MARK: Race control, track status, the session clock, qualifying parts
        var phaseStart: [Int: Double] = [:]
        if isQuali {
            for p in 1...3 { phaseStart[p] = rc.first { $0.1.int("qualifying_phase") == p }?.0 }
        }
        var deleted = Set<String>()
        var trackStatus = "1"
        var sc = 0, red = false, trackYellow = false
        var yellows = Set<Int>()
        let partMinutes: [Double] = session.name.localizedCaseInsensitiveContains("sprint") ? [12, 10, 8] : [18, 15, 12]
        var clockLeft = isRace ? 7_200_000 : isQuali ? partMinutes[0] * 60_000 : max(0, schedEnd - schedStart)
        var clockSince: Double?
        func clock(_ t: Double, running: Bool) -> [String: Any] {
            let s = Int(max(0, clockLeft) / 1000)
            return ["Utc": OpenF1.iso(t) + "Z", "Remaining": String(format: "%02d:%02d:%02d", s / 3600, s / 60 % 60, s % 60), "Extrapolating": running]
        }
        emit(recStart, "ExtrapolatedClock", clock(recStart, running: false))
        func startClock(_ t: Double, _ ms: Double? = nil, into b: inout Builder) {
            if let ms { clockLeft = ms }
            guard clockSince == nil, clockLeft > 0 else { return }
            clockSince = t
            b.emit(at(t), "ExtrapolatedClock", clock(t, running: true))
        }
        func stopClock(_ t: Double, into b: inout Builder) {
            guard let since = clockSince else { return }
            clockLeft -= t - since
            clockSince = nil
            b.emit(at(t), "ExtrapolatedClock", clock(t, running: false))
        }
        if isRace { startClock(started, into: &self) }
        var phase = 0
        var practiceClockStarted = false
        let deletion = #/CAR (\d+) .*TIME (\d+:\d+\.\d+) DELETED/#

        for (index, (t, r)) in rc.enumerated() {
            let msg = (r.str("message") ?? "").uppercased()
            let flag = r.str("flag") ?? ""
            let scope = r.str("scope") ?? ""
            while isQuali, phase < 3, let next = phaseStart[phase + 1], next <= t {
                phase += 1
                if phase > 1 { emit(at(next), "TimingData", ["SessionPart": phase]) }
                stopClock(next, into: &self)
                startClock(next, partMinutes[phase - 1] * 60_000, into: &self)
            }
            if !isRace && !isQuali && !practiceClockStarted && flag == "GREEN" {
                practiceClockStarted = true
                startClock(t, into: &self)
            }

            var m: [String: Any] = ["Utc": OpenF1.iso(t), "Category": r.str("category") ?? "Other", "Message": r.str("message") ?? ""]
            if let lap = r.int("lap_number") { m["Lap"] = lap }
            if !flag.isEmpty { m["Flag"] = flag }
            if !scope.isEmpty { m["Scope"] = scope }
            if let s = r.int("sector") { m["Sector"] = s }
            if let d = r.driver { m["RacingNumber"] = d }
            emit(at(t), "RaceControlMessages", ["Messages": ["\(index)": m]])

            if let hit = msg.firstMatch(of: deletion) { deleted.insert("\(hit.1)|\(hit.2)") }

            if r.str("category") == "SafetyCar" {
                if msg.contains("VIRTUAL") || msg.contains("VSC") {
                    sc = msg.contains("ENDING") ? 7 : 6
                } else if msg.contains("DEPLOYED") {
                    sc = 4
                }
            }
            switch flag {
            case "RED":
                red = true
                stopClock(t, into: &self)
            case "GREEN" where scope == "Track":
                if red { startClock(t, into: &self) }
                red = false
            case "CLEAR" where scope == "Track":
                red = false; sc = 0; trackYellow = false; yellows = []
            case "YELLOW", "DOUBLE YELLOW":
                if scope == "Track" { trackYellow = true } else if let s = r.int("sector") { yellows.insert(s) }
            case "CLEAR":
                if let s = r.int("sector") { yellows.remove(s) }
            case "CHEQUERED":
                stopClock(t, into: &self)
            default:
                break
            }
            let status = red ? "5" : sc != 0 ? "\(sc)" : (trackYellow || !yellows.isEmpty) ? "2" : "1"
            if status != trackStatus {
                trackStatus = status
                let names = ["1": "AllClear", "2": "Yellow", "4": "SCDeployed", "5": "Red", "6": "VSCDeployed", "7": "VSCEnding"]
                emit(at(t), "TrackStatus", ["Status": status, "Message": names[status] ?? ""])
            }
        }
        if clockSince != nil, let end = finished ?? lastLapEnd { stopClock(end, into: &self) }
        let partAt = { (t: Double) -> Int in phaseStart.filter { $0.value <= t }.keys.max() ?? 1 }

        // MARK: Positions, gaps, weather
        for (t, r) in positions {
            guard let n = r.driver, let p = r.int("position") else { continue }
            line(at(t), n, ["Position": "\(p)", "Line": p])
        }
        var lastGap: [String: String] = [:]
        func gapText(_ v: Any?) -> String? {
            if let n = v as? NSNumber { return n.doubleValue == 0 ? "" : String(format: "+%.3f", n.doubleValue) }
            if let s = v as? String, let laps = Int(s.filter(\.isNumber)) { return "\(laps)L" }
            return nil
        }
        for (t, r) in intervals where t >= started {
            guard let n = r.driver else { continue }
            let gap = gapText(r["gap_to_leader"]), interval = gapText(r["interval"])
            let key = "\(gap ?? "-")|\(interval ?? "-")"
            guard lastGap[n] != key else { continue }
            lastGap[n] = key
            var f: [String: Any] = [:]
            if let gap { f["GapToLeader"] = gap }
            if let interval { f["IntervalToPositionAhead"] = ["Value": interval] }
            if !f.isEmpty { line(t, n, f) }
        }
        for (t, r) in weather {
            var w: [String: Any] = [:]
            for (k, f) in [("AirTemp", "air_temperature"), ("TrackTemp", "track_temperature"), ("Humidity", "humidity"),
                           ("Pressure", "pressure"), ("Rainfall", "rainfall"), ("WindSpeed", "wind_speed"), ("WindDirection", "wind_direction")] {
                if let v = r.num(f) { w[k] = String(format: v == v.rounded() ? "%.0f" : "%.1f", v) }
            }
            emit(at(t), "WeatherData", w)
        }

        // MARK: Each car's laps: mini-sectors, lap counts, tyres, pit lane
        var stintRows: [String: [Row]] = [:]
        for r in rows("stints") { if let n = r.driver { stintRows[n, default: []].append(r) } }
        func stints(_ num: String, lapsDone: Int) -> [[String: Any]] {
            var out: [[String: Any]] = []
            for s in (stintRows[num] ?? []).sorted(by: { ($0.int("stint_number") ?? 0) < ($1.int("stint_number") ?? 0) }) {
                let first = s.int("lap_start") ?? 1, last = s.int("lap_end") ?? Int.max, age = s.int("tyre_age_at_start") ?? 0
                guard first <= lapsDone + 1 else { break }
                let driven = max(0, min(lapsDone, last) - first + 1)
                out.append(["Compound": s.str("compound") ?? "UNKNOWN", "New": age == 0 ? "true" : "false", "TotalLaps": age + driven, "StartLaps": age])
            }
            return out
        }

        // A lap that took far longer than the usual one went through the garage (or sat out a red
        // flag): F1 shows no time for it
        let durations = allLaps.compactMap(\.duration).sorted()
        let longest = durations.isEmpty ? Double.infinity : durations[durations.count / 2] * 1.8

        var results: [Result] = []
        for num in nums {
            let list = laps[num] ?? []
            emit(recStart, "TimingAppData", ["Lines": [num: ["Stints": stints(num, lapsDone: 0)]]])
            for (i, l) in list.enumerated() {
                if let s = l.start {
                    // New lap: mini-sectors empty, then fill in as the car gets to them
                    var reset: [String: Any] = [:]
                    for k in 0..<3 where segCount[k] > 0 {
                        reset["\(k)"] = ["Segments": Dictionary(uniqueKeysWithValues: (0..<segCount[k]).map { ("\($0)", ["Status": 0]) })]
                    }
                    line(at(s), num, ["Sectors": reset])
                    var sectorStart = s
                    for k in 0..<3 {
                        guard let d = l.sectors[k] else { break }
                        let segs = l.segments[k]
                        for (j, status) in segs.enumerated() where status != 0 {
                            let t = sectorStart + d * 1000 * Double(j + 1) / Double(segs.count)
                            line(at(t), num, ["Sectors": ["\(k)": ["Segments": ["\(j)": ["Status": status]]]]])
                        }
                        sectorStart += d * 1000
                        results.append(Result(at: sectorStart, kind: .sector(k), num: num, seconds: d, lap: l.n))
                    }
                    if !isRace && l.pitOut {
                        line(at(s), num, ["InPit": false, "PitOut": true])
                        line(at(s + 15_000), num, ["PitOut": false])
                    }
                }
                // The lap's done when it has a time, or else when the next one starts. It can't end
                // after the next one starts: OpenF1 sometimes times a garage lap to when the car
                // next crossed the line, which would send the lap count backwards. (A few ms over
                // is just rounding: the time stands.)
                let next = i + 1 < list.count ? list[i + 1] : nil
                guard var end = l.end ?? next?.start else { continue }
                var timed = l.end != nil
                if let ns = next?.start, end > ns {
                    if end > ns + 1000 { timed = false }
                    end = ns
                }
                line(at(end), num, ["NumberOfLaps": l.n])
                emit(at(end), "TimingAppData", ["Lines": [num: ["Stints": stints(num, lapsDone: l.n)]]])
                if let d = l.duration, timed, d <= longest {
                    results.append(Result(at: end, kind: .lap, num: num, seconds: d, lap: l.n, part: partAt(l.start ?? end)))
                }
                // Practice and qualifying: in the garage after the last lap of a run, unless the car
                // has left again by then (a lap with no time, or timed past the next, ends as that starts)
                if !isRace, next == nil || next?.pitOut == true, end + 5_000 < next?.start ?? .infinity {
                    line(at(end + 5_000), num, ["InPit": true])
                }
            }
        }

        // Pit stops in a race: in the lane for its lane time
        if isRace {
            var stops: [String: Int] = [:]
            for (t, r) in pits {
                guard let n = r.driver else { continue }
                stops[n, default: 0] += 1
                line(at(t), n, ["InPit": true, "PitOut": false, "NumberOfPitStops": stops[n]!])
                let lane = r.num("lane_duration") ?? r.num("pit_duration") ?? 22
                let out = t + min(lane, 60) * 1000
                line(at(out), n, ["InPit": false, "PitOut": true])
                line(at(out + 15_000), n, ["PitOut": false])
            }
            // Out of the race: after their last lap (or stop)
            for r in classification where r.bool("dnf") || r.bool("dns") {
                guard let n = r.driver else { continue }
                let lastLap = (laps[n] ?? []).compactMap { $0.end ?? $0.start }.max()
                let lastStop = pits.filter { $0.1.driver == n }.map(\.0).max()
                let t = r.bool("dns") ? recStart : max(lastLap ?? started, lastStop ?? 0) + 30_000
                line(at(t), n, ["Retired": true])
            }
        }

        // Qualifying knockouts, at the start of the next part
        if isQuali {
            for p in 1...2 {
                if let t = phaseStart[p + 1] { results.append(Result(at: t, kind: .knockout, part: p)) }
            }
        }

        // MARK: Results in time order: personal and session bests, gaps in practice and qualifying
        results.sort { $0.at < $1.at }
        var bestSector: [String: [Double]] = [:]
        var sessionSector = [Double](repeating: .infinity, count: 3)
        // Each driver's place in each sector's ranking of personal bests (TimingStats BestSectors)
        var sectorRank = [[String: Int]](repeating: [:], count: 3)
        var bestLap: [String: Double] = [:]
        var sessionLap = Double.infinity
        var holder: String?
        var partBest = [[String: Double]](repeating: [:], count: 3)
        var knockedOut = Set<String>()
        for r in results {
            switch r.kind {
            case .sector(let k):
                var mine = bestSector[r.num] ?? [.infinity, .infinity, .infinity]
                let pb = r.seconds < mine[k], ob = r.seconds < sessionSector[k]
                if pb { mine[k] = r.seconds; bestSector[r.num] = mine }
                if ob { sessionSector[k] = r.seconds }
                line(at(r.at), r.num, ["Sectors": ["\(k)": ["Value": String(format: "%.3f", r.seconds), "PersonalFastest": pb, "OverallFastest": ob]]])
                if pb {
                    // Re-rank the sector: send the new best, and every place that moved
                    let ranked = bestSector.filter { $0.value[k].isFinite }.sorted { $0.value[k] < $1.value[k] }
                    var s: [String: Any] = [:]
                    for (i, (n, times)) in ranked.enumerated() where n == r.num || sectorRank[k][n] != i + 1 {
                        sectorRank[k][n] = i + 1
                        s[n] = ["BestSectors": ["\(k)": ["Value": String(format: "%.3f", times[k]), "Position": i + 1]]]
                    }
                    emit(at(r.at), "TimingStats", ["Lines": s])
                }
            case .lap:
                let text = Self.lapText(r.seconds)
                let valid = !deleted.contains("\(r.num)|\(text)")
                let pb = valid && r.seconds < (bestLap[r.num] ?? .infinity)
                let ob = valid && r.seconds < sessionLap
                var f: [String: Any] = ["LastLapTime": ["Value": text, "PersonalFastest": pb, "OverallFastest": ob]]
                if pb {
                    bestLap[r.num] = r.seconds
                    f["BestLapTime"] = ["Value": text, "Lap": r.lap]
                }
                var partChanged = false
                if isQuali && valid && r.seconds < (partBest[r.part - 1][r.num] ?? .infinity) {
                    partBest[r.part - 1][r.num] = r.seconds
                    f["BestLapTimes"] = ["\(r.part - 1)": ["Value": text]]
                    partChanged = true
                }
                line(at(r.at), r.num, f)
                if ob {
                    sessionLap = r.seconds
                    var s: [String: Any] = [r.num: ["PersonalBestLapTime": ["Position": 1, "Value": text, "Lap": r.lap]]]
                    if let h = holder, h != r.num { s[h] = ["PersonalBestLapTime": ["Position": 2]] }
                    holder = r.num
                    emit(at(r.at), "TimingStats", ["Lines": s])
                }
                if isQuali && partChanged {
                    emit(at(r.at), "TimingData", Self.gaps(partBest[r.part - 1], part: r.part))
                } else if !isRace && !isQuali && pb {
                    emit(at(r.at), "TimingData", Self.gaps(bestLap, part: nil))
                }
            case .knockout:
                let cut = r.part == 1 ? (nums.count > 20 ? 17 : 16) : 11
                let running = nums.filter { !knockedOut.contains($0) }
                let ranked = running.sorted { (partBest[r.part - 1][$0] ?? .infinity) < (partBest[r.part - 1][$1] ?? .infinity) }
                var f: [String: Any] = [:]
                for (i, n) in ranked.enumerated() where i + 1 >= cut {
                    knockedOut.insert(n)
                    f[n] = ["KnockedOut": true]
                }
                if !f.isEmpty { emit(at(r.at), "TimingData", ["Lines": f]) }
            }
        }

        // MARK: Team radio: each clip a TeamRadio capture from when it was recorded. OpenF1 gives
        // its whole URL, which goes in as the Path (F1's own are relative to the session's folder).
        var clips = 0
        for (t, r) in timed(rows("team_radio")) where t <= recEnd {
            guard let n = r.driver, let url = r.str("recording_url"), !url.isEmpty else { continue }
            emit(at(t), "TeamRadio", ["Captures": ["\(clips)": ["Utc": OpenF1.iso(t) + "Z", "RacingNumber": n, "Path": url]]])
            clips += 1
        }

        // A last frame at the end, so the replay runs to it
        emit(recEnd, "Heartbeat", ["Utc": OpenF1.iso(recEnd) + "Z"])

        // MARK: Patches → frames
        pending.sort { ($0.at, $0.seq) < ($1.at, $1.seq) }
        let msgs = pending.map { Msg(at: $0.at - recStart, topic: $0.topic, lo: $0.lo, hi: $0.hi) }
        pending = []
        var times: [Double] = []
        var firstMsg: [Int32] = []
        for (k, m) in msgs.enumerated() {
            let ft = (m.at / Archive.frameMs).rounded(.up) * Archive.frameMs + recStart
            if times.last != ft {
                times.append(ft)
                firstMsg.append(Int32(k))
            }
        }
        firstMsg.append(Int32(msgs.count))
        let rec = Recording(times: times, msgs: msgs, firstMsg: firstMsg, bodies: bodies, nums: [], pos: Rows(width: 0), car: Rows(width: 0))
        rec.name = [session.meetingName, session.name].filter { !$0.isEmpty }.joined(separator: " · ")
        // A minute before the lights
        if isRace { rec.startAt = max(recStart, started - 60_000) }
        return OpenF1Timing.Built(rec: rec, plan: OpenF1Plan(key: session.key, nums: nums, start: recStart, end: recEnd))
    }

    /// 88.575 → "1:28.575"
    static func lapText(_ seconds: Double) -> String {
        let mins = Int(seconds / 60)
        let secs = seconds - Double(mins * 60)
        return mins > 0 ? String(format: "%d:%06.3f", mins, secs) : String(format: "%.3f", secs)
    }

    /// Gaps to the fastest and to the car ahead, from best laps. In qualifying they go in that
    /// part's Stats, otherwise on the line itself.
    static func gaps(_ best: [String: Double], part: Int?) -> [String: Any] {
        let order = best.sorted { $0.value < $1.value }
        var lines: [String: Any] = [:]
        for (i, (num, t)) in order.enumerated() {
            let fields = [
                "TimeDiffToFastest": i == 0 ? "" : String(format: "+%.3f", t - order[0].value),
                "TimeDiffToPositionAhead": i == 0 ? "" : String(format: "+%.3f", t - order[i - 1].value),
            ]
            lines[num] = part.map { ["Stats": ["\($0 - 1)": fields]] } ?? fields
        }
        return ["Lines": lines]
    }
}
