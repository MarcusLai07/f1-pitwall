import Foundation

/// Where the map puts a car when F1 sends no positions, from the times it passes each mini-sector
@MainActor
func carPlaceChecks(_ c: Checks) {
    c.check("car place: mini-sectors split each timing sector evenly") {
        c.expect(close(layout.ends, [0.1, 0.2, 0.45, 0.7, 0.85, 1]), "ends are \(layout.ends)")
        let unmeasured = MiniSectorLayout(counts: [1, 2, 1], sectors: nil, lapMeters: 5000)!
        c.expect(close(unmeasured.ends, [0.25, 0.5, 0.75, 1]), "with no measured sectors, they're even round the lap")
    }

    c.check("car place: a car is at a mini-sector's end as it passes it") {
        let track = Track()
        track.pass(0, at: 10)
        c.expect(close(track.place(at: 10), 0.1), "at mini-sector 1: \(track.told(at: 10))")
        track.pass(1, at: 20)
        c.expect(close(track.place(at: 21), 0.2, within: 0.03), "at mini-sector 2: \(track.told(at: 21))")
    }

    c.check("car place: it moves on at the pace it took there the last time through") {
        let track = Track()
        track.lap(from: 0, each: 10)
        track.pass(0, at: 70)
        // Mini-sector 2 is a tenth of the lap and took 10 s: half of it is done in 5 s
        c.expect(close(track.place(at: 75), 0.15), "halfway in time: \(track.told(at: 75))")
    }

    c.check("car place: a late car waits before the next mini-sector, never past it") {
        let track = Track()
        track.lap(from: 0, each: 10)
        track.pass(0, at: 70)
        var last = 0.0
        for t in stride(from: 70.0, through: 180, by: 0.5) {
            guard let f = track.place(at: t) else { return c.expect(false, "off the map at \(t) s") }
            c.expect(f >= last && f < 0.2, "at \(t) s it's at \(f), after \(last)")
            last = f
        }
    }

    c.check("car place: a lap runs forwards, without jumps") {
        // Each lap quicker than the last, so every pass comes before the estimate gets there
        let track = Track()
        track.lap(from: 0, each: 10)
        var last = track.place(at: 69) ?? .nan
        for i in 0..<6 {
            let t = 69 + Double(i) * 9
            track.pass(i, at: t)
            for s in stride(from: 0.0, to: 9, by: 0.05) {
                let f = track.place(at: t + s) ?? .nan
                let step = (f - last + 1.5).truncatingRemainder(dividingBy: 1) - 0.5
                // A twentieth of a second at lap pace is 0.001 of a lap; catching up is quicker
                c.expect(step >= -1e-9 && step < 0.01, "at \(t + s) s it went from \(last) to \(f)")
                last = f
            }
        }
    }

    c.check("car place: a new lap clears the last one's mini-sectors, and starts again") {
        let track = Track()
        track.lap(from: 0, each: 10)
        // F1 clears the lap as the car passes mini-sector 1, whose colour stays from the lap before
        track.statuses["1"] = [2049, 0, 0, 0, 0, 0]
        track.send(at: 70)
        c.expect(close(track.place(at: 71), 0.11, within: 0.02), "a second later: \(track.told(at: 71))")
    }

    c.check("car place: F1 recolouring a mini-sector isn't the car passing it") {
        let track = Track()
        for i in 0..<4 { track.pass(i, at: Double(i) * 10) }
        let expected = track.place(at: 38)
        track.statuses["1"]![1] = 2048
        track.send(at: 35)
        c.expect(track.place(at: 38), expected, "three seconds on")
    }

    c.check("car place: in the pit lane it's at the line, then off the map in its garage") {
        let track = Track()
        for i in 0..<6 { track.pass(i, at: Double(i) * 10) }
        track.flags["1"] = #""InPit": true, "#
        track.send(at: 55)
        c.expect(track.inPit(at: 60), true, "in the lane")
        c.expect(track.place(at: 60), 0, "at the line")
        c.expect(track.place(at: 84), 0, "just under half a minute in")
        c.expect(track.place(at: 86), nil, "over half a minute in")
        track.flags = [:]
        track.pass(0, at: 90)
        c.expect(track.inPit(at: 91), false, "out again")
        c.expect(close(track.place(at: 91), 0.11, within: 0.02), "back on track: \(track.told(at: 91))")
    }

    c.check("car place: a car that retired or went quiet is off the map") {
        let quiet = Track()
        quiet.pass(0, at: 0)
        c.expect(quiet.place(at: 119) != nil, "still there after 119 s")
        c.expect(quiet.place(at: 121), nil, "gone after 121 s")
        let out = Track()
        out.pass(0, at: 0)
        out.flags["1"] = #""Retired": true, "#
        out.send(at: 5)
        c.expect(out.place(at: 6), nil, "retired")
    }

    c.check("car place: after a seek, nothing is left from where the replay was") {
        let track = Track()
        for i in 0..<4 { track.pass(i, at: Double(i) * 10) }
        track.statuses = [:]
        track.send(at: 40, jump: true)
        c.expect(track.place(at: 41), nil, "place")
    }

    c.check("car place: after a seek, a car goes at the others' pace until it has its own") {
        let track = Track()
        for car in ["2", "3", "4"] { track.lap(from: 0, each: 20, car: car) }
        track.statuses = [:]
        track.send(at: 200, jump: true)
        track.pass(0, at: 210)
        // They took 20 s through mini-sector 2, a tenth of the lap: half of it is done in 10 s
        c.expect(close(track.place(at: 220), 0.15), "halfway in time: \(track.told(at: 220))")
    }

    c.check("car place: after a seek, a car already in the pits is in its garage") {
        let track = Track()
        track.pass(0, at: 0)
        track.flags["1"] = #""InPit": true, "#
        track.send(at: 100, jump: true)
        c.expect(track.place(at: 101), nil, "off the map at once")
    }
}

// MARK: - A made-up track

/// Six mini-sectors, two in each timing sector; the sectors end at 0.2, 0.7 and the line
private let layout = MiniSectorLayout(counts: [2, 2, 2], sectors: [0.2, 0.7], lapMeters: 5000)!

private func close(_ a: Double?, _ b: Double, within: Double = 1e-9) -> Bool { a.map { abs($0 - b) <= within } ?? false }
private func close(_ a: [Double], _ b: [Double]) -> Bool { a.count == b.count && zip(a, b).allSatisfy { close($0, $1) } }

/// Four cars on it, followed by a store as the board's is, with a clock the check sets. Most
/// checks only move car 1. Seconds.
@MainActor
private final class Track {
    private let store = PitwallStore(account: F1Account(keychain: false))
    private var now = 0.0
    /// Each car's mini-sectors as F1 sends them: 0 until it passes, as for a car with none here
    var statuses: [String: [Int]] = [:]
    /// Other fields of each car's timing, as JSON
    var flags: [String: String] = [:]

    init() {
        store.wallNow = { [unowned self] in MainActor.assumeIsolated { self.now * 1000 } }
        send(at: -1)
    }

    /// The cars' timing as it stands, reaching the board at `t`
    func send(at t: Double, jump: Bool = false) {
        now = t
        let lines = ["1", "2", "3", "4"].map { car in
            let passed = statuses[car] ?? [0, 0, 0, 0, 0, 0]
            let sectors = [0, 2, 4].map { #"{"Segments": [{"Status": \#(passed[$0])}, {"Status": \#(passed[$0 + 1])}]}"# }
            return #""\#(car)": {\#(flags[car] ?? "")"Sectors": [\#(sectors.joined(separator: ", "))]}"#
        }
        store.replace(["TimingData": try! JSON.parse(#"{"Lines": {\#(lines.joined(separator: ", "))}}"#)], clock: nil, jump: jump)
    }

    /// A car passes the end of mini-sector `i` (from 0); the first also starts a new lap
    func pass(_ i: Int, at t: Double, car: String = "1") {
        if i == 0 { statuses[car] = [0, 0, 0, 0, 0, 0] }
        statuses[car]![i] = 2049
        send(at: t)
    }

    /// A whole lap, passing each mini-sector `each` seconds after the last
    func lap(from t: Double, each: Double, car: String = "1") {
        for i in 0..<6 { pass(i, at: t + Double(i + 1) * each, car: car) }
    }

    func place(at t: Double) -> Double? { store.progress.place("1", at: t * 1000, layout)?.fraction }
    func inPit(at t: Double) -> Bool? { store.progress.place("1", at: t * 1000, layout)?.inPit }
    func told(at t: Double) -> String { place(at: t).map { "\($0)" } ?? "off the map" }
}
