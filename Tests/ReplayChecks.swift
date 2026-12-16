import Foundation

/// OpenF1's tables to a replay: what the board shows at each moment of a session rebuilt from them
@MainActor
func replayChecks(_ c: Checks) {
    c.check("replay: a race starts in the order the cars lined up, not the order they're numbered") {
        let r = try Replay(race)
        c.expect(r.rows(at: -60).map(\.tla), ["TWO", "ONE", "TRI"], "before the start")
        c.expect(r.rows(at: -60).map(\.grid), [1, 2, 3], "grid")
    }

    c.check("replay: places change when OpenF1 says they did") {
        let r = try Replay(race)
        c.expect(r.rows(at: 49).map(\.tla), ["TWO", "ONE", "TRI"], "just before")
        c.expect(r.rows(at: 51).map(\.tla), ["ONE", "TWO", "TRI"], "just after")
    }

    c.check("replay: a lap fills in sector by sector, and counts once it's done") {
        // Car 1's first lap: 30 s, 36 s and 24 s, with two mini-sectors in each sector
        let r = try Replay(race)
        c.expect(r.row("1", at: 14).sectors.map(\.segments), [[0, 0], [0, 0], [0, 0]], "before the first mini-sector")
        c.expect(r.row("1", at: 16).sectors.map(\.segments), [[2049, 0], [0, 0], [0, 0]], "halfway through sector 1")
        c.expect(r.row("1", at: 31).sectors.map(\.cell.value), ["30.000", "", ""], "after sector 1")
        c.expect(r.row("1", at: 67).sectors.map(\.cell.value), ["30.000", "36.000", ""], "after sector 2")
        c.expect(r.row("1", at: 89).laps, 0, "laps before the line")
        c.expect(r.row("1", at: 91).laps, 1, "laps after the line")
        c.expect(r.row("1", at: 91).lastLap.value, "1:30.000", "lap time")
        c.expect(r.row("1", at: 91).sectors.map(\.segments), [[0, 0], [0, 0], [0, 0]], "a new lap starts empty")
    }

    c.check("replay: a lap with no start time begins where the last one ended") {
        // Car 1's second lap has none: it ends 89 s after the first did
        let r = try Replay(race)
        c.expect(r.row("1", at: 178).laps, 1, "just before")
        c.expect(r.row("1", at: 180).laps, 2, "just after")
        c.expect(r.row("1", at: 180).lastLap.value, "1:29.000", "lap time")
    }

    c.check("replay: personal and session bests are marked as they stood then") {
        // Car 2 laps in 1:31, then 1:28.500, the fastest so far
        let r = try Replay(race)
        c.expect(r.row("1", at: 91).lastLap, TimeCell(value: "1:30.000", pb: true, ob: true), "the first lap home")
        c.expect(r.row("2", at: 92).lastLap, TimeCell(value: "1:31.000", pb: true, ob: false), "slower")
        c.expect(r.row("2", at: 181).lastLap, TimeCell(value: "1:28.500", pb: true, ob: true), "faster than everyone")
        c.expect(r.row("1", at: 270).lastLap, TimeCell(value: "1:29.500", pb: false, ob: false), "slower than its own best")
        c.expect(r.row("1", at: 270).bestLap.value, "1:29.000", "its best stands")
        c.expect(r.rows(at: 92).first { $0.bestLap.ob }?.num, "1", "fastest lap after one lap")
        c.expect(r.rows(at: 181).first { $0.bestLap.ob }?.num, "2", "fastest lap after two")
    }

    c.check("replay: a deleted lap time is never a best") {
        var tables = race
        tables["race_control"]!.append(["date": time(95), "category": "Other", "message": "CAR 1 (ONE) TIME 1:30.000 DELETED - TRACK LIMITS AT TURN 4"])
        let r = try Replay(tables)
        c.expect(r.row("1", at: 91).lastLap, TimeCell(value: "1:30.000", pb: false, ob: false), "the deleted lap")
        c.expect(r.row("1", at: 91).bestLap.value, "", "its best")
        c.expect(r.row("2", at: 92).lastLap.ob, true, "the next car home has the fastest lap")
    }

    c.check("replay: gaps read as the tower shows them") {
        let r = try Replay(race)
        c.expect(r.row("1", at: 65).gap, "", "the leader")
        c.expect(r.row("2", at: 65).gap, "+1.234", "seconds behind")
        c.expect(r.row("2", at: 65).interval, "+1.234", "to the car ahead")
        c.expect(r.row("3", at: 65).gap, "1L", "a lap down")
        c.expect(r.row("2", at: 75).gap, "+2.500", "seconds behind, later")
    }

    c.check("replay: a pit stop lasts its time in the lane, and changes the tyres") {
        // Car 2 enters at 2:00 for 25 s, after one lap on softs. Not 22 s: the app guesses that
        // when a stop has no time.
        let r = try Replay(race)
        c.expect(r.row("2", at: 119).status, .run, "before")
        c.expect(r.row("2", at: 121).status, .pit, "in the lane")
        c.expect(r.row("2", at: 121).pitStops, 1, "stops")
        c.expect(r.row("2", at: 144).status, .pit, "still in the lane")
        c.expect(r.row("2", at: 146).status, .pitOut, "leaving")
        c.expect(r.row("2", at: 161).status, .run, "back on track")
        c.expect(r.row("2", at: -60).tyre, TyreInfo(compound: "SOFT", age: 3, isNew: false), "tyres at the start: used, three laps old")
        c.expect(r.row("2", at: 181).tyre, TyreInfo(compound: "HARD", age: 1, isNew: true), "tyres after the stop")
    }

    c.check("replay: each pit stop counts") {
        var tables = race
        tables["pit"]!.append(["date": time(170), "driver_number": 2, "lane_duration": 25])
        let r = try Replay(tables)
        c.expect([119, 121, 169, 171].map { r.row("2", at: $0).pitStops }, [0, 1, 1, 2], "stops")
    }

    c.check("replay: a car that retires is out half a minute after its last lap") {
        // Car 3's only lap ends at 1:33
        let r = try Replay(race)
        c.expect(r.row("3", at: 122).status, .run, "before")
        c.expect(r.row("3", at: 124).status, .out, "after")
    }

    c.check("replay: race control's flags set the track status") {
        var tables = race
        tables["race_control"]! += [
            ["date": time(20), "category": "Flag", "flag": "YELLOW", "scope": "Sector", "sector": 3, "message": "YELLOW IN TRACK SECTOR 3"],
            ["date": time(30), "category": "Flag", "flag": "CLEAR", "scope": "Sector", "sector": 3, "message": "CLEAR IN TRACK SECTOR 3"],
            ["date": time(40), "category": "SafetyCar", "message": "SAFETY CAR DEPLOYED"],
            ["date": time(50), "category": "Flag", "flag": "CLEAR", "scope": "Track", "message": "TRACK CLEAR"],
            ["date": time(60), "category": "SafetyCar", "message": "VSC DEPLOYED"],
            ["date": time(70), "category": "Flag", "flag": "RED", "scope": "Track", "message": "RED FLAG"],
        ]
        let r = try Replay(tables)
        let status = { r.state(at: $0)["TrackStatus"]?["Status"]?.string }
        c.expect([10, 21, 31, 41, 51, 61, 71].map(status), ["1", "2", "1", "4", "1", "6", "5"], "status")
    }

    c.check("replay: qualifying knocks out the slowest six of 22 as the next part starts") {
        // In part 1 each car is a tenth slower than the one before; in part 2, a tenth faster
        let r = try Replay(qualifying(cars: 22), session: session(type: "Qualifying"))
        let out = { (t: Double) in r.rows(at: t).filter(\.knockedOut).compactMap { Int($0.num) }.sorted() }
        c.expect(out(1199), [], "before part 2")
        c.expect(out(1201), [17, 18, 19, 20, 21, 22], "in part 2")
        c.expect(out(2399), [17, 18, 19, 20, 21, 22], "before part 3")
        c.expect(out(2401), [1, 2, 3, 4, 5, 6, 17, 18, 19, 20, 21, 22], "in part 3")
        c.expect(r.row("3", at: 1199).gap, "+0.200", "gap to the fastest, in part 1")
        c.expect(r.row("3", at: 1199).interval, "+0.100", "gap to the car ahead, in part 1")
        c.expect(r.row("3", at: 1201).gap, "", "part 2 starts with no gaps")
    }

    c.check("replay: qualifying with 20 cars knocks out the slowest five") {
        let r = try Replay(qualifying(cars: 20), session: session(type: "Qualifying"))
        c.expect(r.rows(at: 1201).filter(\.knockedOut).compactMap { Int($0.num) }.sorted(), [16, 17, 18, 19, 20], "in part 2")
    }

    c.check("replay: practice shows gaps between best laps") {
        let r = try Replay(practice, session: session(type: "Practice"))
        c.expect(r.row("2", at: 192).gap, "+1.000", "after a lap each")
        c.expect(r.row("2", at: 276).gap, "+6.000", "once car 1 goes quicker")
    }

    c.check("replay: between runs in practice, a car is in its garage") {
        let r = try Replay(practice, session: session(type: "Practice"))
        c.expect(r.row("1", at: 99).status, .pit, "before its first run")
        c.expect(r.row("1", at: 101).status, .pitOut, "leaving")
        c.expect(r.row("1", at: 200).status, .run, "on its run")
        c.expect(r.row("1", at: 281).status, .pit, "after its run")
        c.expect(r.row("1", at: 899).status, .pit, "just before the next")
        c.expect(r.row("1", at: 901).status, .pitOut, "leaving again")
    }

    c.check("replay: a car that has left its garage stays out, however the lap before was timed") {
        // Car 1 leaves again at 900. The lap before started at 190, and OpenF1 can time it past
        // then, to just before then, or not at all.
        for (name, duration) in [("past the out-lap's start", 800), ("to 3 s before it", 707), ("not timed", nil)] as [(String, Double?)] {
            var tables = practice
            tables["laps"]![1]["lap_duration"] = duration
            let r = try Replay(tables, session: session(type: "Practice"))
            c.expect([901, 906, 914].map { r.row("1", at: $0).status }, [.pitOut, .pitOut, .pitOut], "leaving, \(name)")
            c.expect([916, 950, 989].map { r.row("1", at: $0).status }, [.run, .run, .run], "on its run, \(name)")
            c.expect(r.row("1", at: 996).status, .pit, "after its run, \(name)")
        }
    }

    c.check("replay: a lap through the garage counts, but shows no time") {
        // Car 2's second lap is timed past the start of its third, which is also through the garage
        let r = try Replay(practice, session: session(type: "Practice"))
        c.expect(r.row("2", at: 699).laps, 1, "laps, during the first")
        c.expect(r.row("2", at: 701).laps, 2, "laps, as the next one starts")
        c.expect(r.row("2", at: 1199).laps, 2, "laps, during the second")
        c.expect(r.row("2", at: 1201).laps, 3, "laps, after it")
        c.expect(r.row("2", at: 1201).lastLap.value, "1:31.000", "last lap with a time")
    }

    c.check("replay: tables with no laps or places are an error, not an empty board") {
        c.expectThrows("empty tables") { _ = try OpenF1Timing.build(session: session(type: "Race"), tables: [:]) }
    }
}

// MARK: - A made-up session

/// A replay built from `tables`, read at seconds after the start
@MainActor
private struct Replay {
    let rec: Recording

    init(_ tables: [String: [[String: Any]]], session: SessionRef = session(type: "Race")) throws {
        rec = try OpenF1Timing.build(session: session, tables: tables).rec
    }

    /// The topics `t` seconds after the start, from the last frame by then
    func state(at t: Double) -> LiveState {
        rec.state(at: (rec.times.lastIndex { $0 <= start + t * 1000 }) ?? 0)
    }

    func rows(at t: Double) -> [DriverRow] { TimingModel.rows(state(at: t)) }

    func row(_ num: String, at t: Double) -> DriverRow { rows(at: t).first { $0.num == num }! }
}

/// The start: 2030-03-04 15:00:00 UTC
private let start = 1_898_866_800_000.0

/// `t` seconds after the start, as OpenF1 writes it
private func time(_ t: Double) -> String {
    let s = Int(t) + 15 * 3600
    return String(format: "2030-03-04T%02d:%02d:%02d.000000+00:00", s / 3600, s / 60 % 60, s % 60)
}

private func session(type: String) -> SessionRef {
    SessionRef(key: 1, year: 2030, name: type, type: type, meetingKey: 1, meetingName: "Test Grand Prix", location: "Testville",
               start: Date(timeIntervalSince1970: start / 1000), end: Date(timeIntervalSince1970: start / 1000 + 3600), gmtOffset: "00:00:00")
}

private func driver(_ num: Int, _ tla: String) -> [String: Any] {
    ["driver_number": num, "name_acronym": tla, "team_name": "Team \(num)", "team_colour": "3366CC"]
}

private func lap(_ num: Int, _ n: Int, from t: Double?, _ sectors: [Double], total: Double, pitOut: Bool = false) -> [String: Any] {
    var row: [String: Any] = ["driver_number": num, "lap_number": n, "lap_duration": total, "is_pit_out_lap": pitOut]
    if let t { row["date_start"] = time(t) }
    for (k, s) in sectors.enumerated() {
        row["duration_sector_\(k + 1)"] = s
        row["segments_sector_\(k + 1)"] = [2049, 2049]
    }
    return row
}

/// Three cars: 2 starts ahead of 1 and 3, loses the lead at 0:50 and stops at 2:00; 3 retires
private let race: [String: [[String: Any]]] = [
    "drivers": [driver(1, "ONE"), driver(2, "TWO"), driver(3, "TRI")],
    "position": [
        ["date": time(-600), "driver_number": 2, "position": 1],
        ["date": time(-600), "driver_number": 1, "position": 2],
        ["date": time(-600), "driver_number": 3, "position": 3],
        ["date": time(50), "driver_number": 1, "position": 1],
        ["date": time(50), "driver_number": 2, "position": 2],
    ],
    "laps": [
        lap(1, 1, from: 0, [30, 36, 24], total: 90),
        lap(1, 2, from: nil, [29, 36, 24], total: 89),
        lap(1, 3, from: nil, [29.5, 36, 24], total: 89.5),
        lap(2, 1, from: 0, [31, 36, 24], total: 91),
        lap(2, 2, from: 91, [28.5, 36, 24], total: 88.5),
        lap(3, 1, from: 0, [32, 36, 25], total: 93),
    ],
    // A race's gaps are asked for in three parts
    "intervals0": [
        ["date": time(60), "driver_number": 1, "gap_to_leader": 0, "interval": 0],
        ["date": time(60), "driver_number": 2, "gap_to_leader": 1.234, "interval": 1.234],
    ],
    "intervals1": [["date": time(62), "driver_number": 3, "gap_to_leader": "+1 LAP", "interval": "+1 LAP"]],
    "intervals2": [["date": time(70), "driver_number": 2, "gap_to_leader": 2.5, "interval": 2.5]],
    "pit": [["date": time(120), "driver_number": 2, "lane_duration": 25]],
    "stints": [
        ["driver_number": 2, "stint_number": 1, "compound": "SOFT", "lap_start": 1, "lap_end": 1, "tyre_age_at_start": 3],
        ["driver_number": 2, "stint_number": 2, "compound": "HARD", "lap_start": 2, "lap_end": 9, "tyre_age_at_start": 0],
    ],
    "race_control": [["date": time(0), "category": "SessionStatus", "message": "SESSION STARTED"]],
    "session_result": [
        ["driver_number": 1, "position": 1, "number_of_laps": 3, "dnf": false, "dns": false],
        ["driver_number": 2, "position": 2, "number_of_laps": 2, "dnf": false, "dns": false],
        ["driver_number": 3, "position": 3, "number_of_laps": 1, "dnf": true, "dns": false],
    ],
]

/// Two cars in practice. Car 1 does two laps, then one more at 15:00; car 2 goes through the garage on laps 2 and 3.
private let practice: [String: [[String: Any]]] = [
    "drivers": [driver(1, "ONE"), driver(2, "TWO")],
    "laps": [
        lap(1, 1, from: 100, [30, 30, 30], total: 90, pitOut: true),
        lap(1, 2, from: 190, [25, 30, 30], total: 85),
        lap(1, 3, from: 900, [30, 30, 30], total: 90, pitOut: true),
        lap(2, 1, from: 100, [31, 30, 30], total: 91, pitOut: true),
        lap(2, 2, from: 191, [30, 30, 540], total: 600),
        lap(2, 3, from: 700, [30, 30, 440], total: 500),
        lap(2, 4, from: 1200, [30, 30, 30], total: 90),
    ],
    "race_control": [["date": time(0), "category": "SessionStatus", "message": "SESSION STARTED"]],
]

/// A lap from each car in part 1, and from the first 16 in part 2. Part 2 starts at 20:00, part 3 at 40:00.
private func qualifying(cars: Int) -> [String: [[String: Any]]] {
    let part1 = (1...cars).map { lap($0, 1, from: 100, [30, 30, 30 + Double($0) / 10], total: 90 + Double($0) / 10) }
    let part2 = (1...16).map { lap($0, 2, from: 1300, [30, 30, 30 - Double($0) / 10], total: 90 - Double($0) / 10) }
    return [
        "drivers": (1...cars).map { driver($0, "D\($0)") },
        "laps": part1 + part2,
        "race_control": (0...2).map {
            ["date": time(Double($0) * 1200), "category": "SessionStatus", "message": "SESSION STARTED", "qualifying_phase": $0 + 1]
        },
    ]
}
