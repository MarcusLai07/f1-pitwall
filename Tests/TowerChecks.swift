import Foundation

/// F1's timing, a snapshot and then patches, to the rows the tower shows
@MainActor
func towerChecks(_ c: Checks) {
    c.check("merge: a patch changes only what it names") {
        let rows = try tower(race, ("TimingData", #"{"Lines": {"2": {"GapToLeader": "+9.999"}}}"#))
        c.expect(rows.map(\.gap), ["", "+9.999", "+4.500"], "gaps")
        c.expect(rows.map(\.interval), ["", "+1.500", "+3.000"], "intervals")
        c.expect(rows[1].lastLap.value, "1:31.000", "last lap")
    }

    c.check("merge: a list is patched by index, keeping the rest of it") {
        let rows = try tower(race,
            ("TimingData", #"{"Lines": {"1": {"Sectors": {"1": {"Value": "36.500", "OverallFastest": true}}}}}"#),
            ("TimingData", #"{"Lines": {"1": {"Sectors": {"0": {"Segments": {"1": {"Status": 2051}}}}}}}"#))
        c.expect(rows[0].sectors.map(\.cell.value), ["28.000", "36.500", "26.000"], "sector times")
        c.expect(rows[0].sectors.map(\.cell.ob), [false, true, false], "fastest of all")
        c.expect(rows[0].sectors[0].segments, [2048, 2051, 2049], "mini-sectors")
    }

    c.check("merge: a list that first arrives as a patch keeps its places") {
        // Car 2 has no sectors yet, and its first news is of sector 2
        let rows = try tower(race, ("TimingData", #"{"Lines": {"2": {"Sectors": {"1": {"Value": "36.900"}}}}}"#))
        c.expect(rows[1].sectors.map(\.cell.value), ["", "36.900", ""], "sector times")
    }

    c.check("tower: the tyres shown are the last set fitted") {
        let rows = try tower(race,
            ("TimingAppData", #"{"Lines": {"1": {"Stints": {"0": {"Compound": "SOFT", "New": "true", "TotalLaps": 12}}}}}"#),
            ("TimingAppData", #"{"Lines": {"1": {"Stints": {"1": {"Compound": "HARD", "New": "false", "TotalLaps": 3}}}}}"#),
            ("TimingAppData", #"{"Lines": {"1": {"Stints": {"1": {"TotalLaps": 4}}}}}"#))
        c.expect(rows[0].tyre, TyreInfo(compound: "HARD", age: 4, isNew: false), "tyres")
    }

    c.check("merge: a patch past a list's end leaves the gap empty") {
        let live = try merged([("RaceControlMessages", #"{"Messages": [{"Message": "FIRST"}]}"#),
                               ("RaceControlMessages", #"{"Messages": {"2": {"Message": "THIRD"}}}"#)])
        c.expect(TimingModel.raceControl(live).map(\.message), ["THIRD", "", "FIRST"], "messages, newest first")
    }

    c.check("merge: _deleted takes entries away") {
        let rows = try tower(race, ("TimingData", #"{"Lines": {"_deleted": ["2"]}}"#))
        c.expect(rows.map(\.tla), ["ONE", "TRI"], "drivers left")
    }

    c.check("tower: rows follow the running order") {
        let rows = try tower(race, ("TimingData", #"{"Lines": {"1": {"Line": 2, "Position": "2"}, "2": {"Line": 1, "Position": "1"}}}"#))
        c.expect(rows.map(\.tla), ["TWO", "ONE", "TRI"], "order")
        c.expect(rows.map(\.position), [1, 2, 3], "positions")
    }

    c.check("tower: a car that isn't in the driver list has no row") {
        let rows = try tower(race, ("TimingData", #"{"Lines": {"99": {"Line": 4, "Position": "4"}}}"#))
        c.expect(rows.map(\.num), ["1", "2", "3"], "cars")
    }

    c.check("tower: the status that matters most wins") {
        // Every flag on, then the most important one off each time
        let flags = ["Retired", "Stopped", "KnockedOut", "InPit", "PitOut"]
        let want: [DriverStatus] = [.out, .stopped, .knockedOut, .pit, .pitOut, .run]
        for (i, status) in want.enumerated() {
            let fields = flags.enumerated().map { #""\#($1)": \#($0 >= i)"# }.joined(separator: ", ")
            let rows = try tower(race, ("TimingData", #"{"Lines": {"3": {\#(fields)}}}"#))
            c.expect(rows[2].status, status, "with \(fields)")
        }
    }

    c.check("tower: a lap over twice the fastest isn't shown as a time") {
        // The fastest best lap is 1:30.000
        let rows = try tower(race, ("TimingData", #"{"Lines": {"1": {"LastLapTime": {"Value": "3:00.000"}}, "2": {"LastLapTime": {"Value": "3:00.001"}}}}"#))
        c.expect(rows[0].lastLap.value, "3:00.000", "exactly twice")
        c.expect(rows[1].lastLap.value, "", "over twice")
    }

    c.check("tower: only the session's fastest lap is marked as the best of all") {
        let rows = try tower(race, ("TimingStats", #"{"Lines": {"1": {"PersonalBestLapTime": {"Position": 2}}, "2": {"PersonalBestLapTime": {"Position": 1}}}}"#))
        c.expect(rows.map(\.bestLap.ob), [false, true, false], "best of all")
    }

    c.check("tower: qualifying shows the gaps and best laps of the part that's on") {
        let quali = [
            ("SessionInfo", #"{"Type": "Qualifying"}"#),
            ("DriverList", #"{"1": {"Tla": "ONE"}}"#),
            ("TimingData", #"""
            {"SessionPart": 1, "Lines": {"1": {"Line": 1, "BestLapTime": {"Value": "1:29.000"},
             "BestLapTimes": [{"Value": "1:30.000"}, {"Value": "1:29.000"}, {"Value": ""}],
             "Stats": [{"TimeDiffToFastest": "+0.100", "TimeDiffToPositionAhead": "+0.010"},
                       {"TimeDiffToFastest": "+0.200", "TimeDiffToPositionAhead": "+0.020"},
                       {"TimeDiffToFastest": "", "TimeDiffToPositionAhead": ""}]}}}
            """#),
        ]
        let one = try tower(quali)[0]
        c.expect([one.gap, one.interval, one.bestLap.value], ["+0.100", "+0.010", "1:30.000"], "part 1")
        let two = try tower(quali, ("TimingData", #"{"SessionPart": 2}"#))[0]
        c.expect([two.gap, two.interval, two.bestLap.value], ["+0.200", "+0.020", "1:29.000"], "part 2")
        // Nothing set in this part yet: the best lap so far stands in
        let three = try tower(quali, ("TimingData", #"{"SessionPart": 3}"#))[0]
        c.expect(three.bestLap.value, "1:29.000", "part 3")
    }

    c.check("race control: newest first, at the times F1 gives to seven digits") {
        let live = try merged([("RaceControlMessages", #"""
        {"Messages": [{"Utc": "2030-03-04T15:03:12", "Lap": 1, "Category": "Flag", "Flag": "GREEN", "Message": "GREEN LIGHT"},
                      {"Utc": "2030-03-04T15:03:12.0581234Z", "Category": "Other", "Message": "LATER"}]}
        """#)])
        let messages = TimingModel.raceControl(live)
        c.expect(messages.map(\.message), ["LATER", "GREEN LIGHT"], "order")
        c.expect(messages.map(\.utc), [1_898_866_992_058, 1_898_866_992_000], "times")
    }
}

// MARK: - Made-up timing

private typealias Patch = (topic: String, json: String)

/// The topics after `patches`, merged one after another as they'd come in
private func merged(_ patches: [Patch]) throws -> LiveState {
    var live: LiveState = [:]
    for p in patches { live[p.topic] = JSON.merge(live[p.topic], try JSON.parse(p.json)) }
    return live
}

/// The tower's rows once `patches` have followed `start`
private func tower(_ start: [Patch], _ patches: Patch...) throws -> [DriverRow] {
    TimingModel.rows(try merged(start + patches))
}

/// Three cars in a race
private let race: [Patch] = [
    ("SessionInfo", #"{"Type": "Race"}"#),
    ("DriverList", #"{"1": {"Tla": "ONE"}, "2": {"Tla": "TWO"}, "3": {"Tla": "TRI"}}"#),
    ("TimingData", #"""
    {"Lines": {
      "1": {"Line": 1, "Position": "1", "GapToLeader": "", "IntervalToPositionAhead": {"Value": ""},
            "LastLapTime": {"Value": "1:30.500"}, "BestLapTime": {"Value": "1:30.000"},
            "Sectors": [{"Value": "28.000", "Segments": [{"Status": 2048}, {"Status": 0}, {"Status": 2049}]},
                        {"Value": "36.000"}, {"Value": "26.000"}]},
      "2": {"Line": 2, "Position": "2", "GapToLeader": "+1.500", "IntervalToPositionAhead": {"Value": "+1.500"},
            "LastLapTime": {"Value": "1:31.000"}, "BestLapTime": {"Value": "1:30.200"}},
      "3": {"Line": 3, "Position": "3", "GapToLeader": "+4.500", "IntervalToPositionAhead": {"Value": "+3.000"},
            "LastLapTime": {"Value": "1:32.000"}, "BestLapTime": {"Value": "1:31.100"}}
    }}
    """#),
]
