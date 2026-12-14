import Foundation

// What the panels show, worked out once per state change by the store and kept only when it
// changes. Views read these, never `store.state`: a view that reads the whole state redraws on
// every frame (2–5 a second) whether or not its part changed.

/// The tower's view of the timing
struct TimingSnapshot: Equatable {
    var rows: [DriverRow] = []
    var kind: SessionKind = .practice
    var part = 0 // qualifying part, 0 outside qualifying
}

/// The session clock as F1 sends it: remaining time, counting down from `utc` while extrapolating
struct ClockSnapshot: Equatable {
    var remainingMs: Double
    var extrapolating: Bool
    var utc: Double?

    /// Time left at track time `now`
    func remaining(at now: Double) -> Double {
        guard extrapolating, let utc else { return max(0, remainingMs) }
        return max(0, remainingMs - (now - utc))
    }
}

struct WeatherSnapshot: Equatable {
    var air: Double?
    var track: Double?
    var wind: Double?
    var humidity: Double?
    var rain: Bool
}

/// The header's view: what's on, laps, track status, clock and weather
struct HeaderSnapshot: Equatable {
    var meeting: String?
    var name: String?
    var gmtOffset: String?
    var lap: Int?
    var totalLaps: Int?
    var trackStatus: String?
    /// The chequered flag is out (or the session's over)
    var finished = false
    var clock: ClockSnapshot?
    var weather: WeatherSnapshot?

    init() {}

    init(_ state: LiveState, session: SessionRef?) {
        let info = state["SessionInfo"]
        meeting = info?["Meeting"]?["Name"]?.string ?? session?.meetingName
        name = info?["Name"]?.string ?? session?.name
        gmtOffset = info?["GmtOffset"]?.string ?? session?.gmtOffset
        lap = state["LapCount"]?["CurrentLap"]?.int
        totalLaps = state["LapCount"]?["TotalLaps"]?.int
        trackStatus = state["TrackStatus"]?["Status"]?.string
        finished = ["Finished", "Finalised", "Ends"].contains(state["SessionStatus"]?["Status"]?.string ?? "")
        if let c = state["ExtrapolatedClock"], let r = F1Time.hms(c["Remaining"]?.string) {
            clock = ClockSnapshot(remainingMs: r * 1000, extrapolating: c["Extrapolating"]?.bool == true, utc: F1Time.parseUtc(c["Utc"]?.string))
        }
        if let w = state["WeatherData"] {
            weather = WeatherSnapshot(air: w["AirTemp"]?.double, track: w["TrackTemp"]?.double, wind: w["WindSpeed"]?.double,
                                      humidity: w["Humidity"]?.double, rain: (w["Rainfall"]?.double ?? 0) > 0)
        }
    }
}

/// One driver's best time in a sector, and its place in that sector's ranking
struct SectorBest: Equatable {
    var num: String
    var value: String
    var position: Int
}
