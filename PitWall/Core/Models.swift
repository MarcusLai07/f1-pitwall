import Foundation
import SwiftUI

/// One session of a season, as the archive index or the schedule lists it
struct SessionRef: Hashable, Identifiable, Codable, Sendable {
    var key: Int
    var year: Int
    var name: String // "Practice 1", "Qualifying", "Sprint", "Race"
    var type: String // "Practice" | "Qualifying" | "Race"
    var meetingKey: Int
    var meetingName: String // "Mexico City Grand Prix"
    var location: String // "Mexico City"
    var countryName: String?
    var countryCode: String?
    var circuitShortName: String? // "Mexico City"
    /// Folder in F1's archive, e.g. "2024/2024-10-27_Mexico_City_Grand_Prix/2024-10-27_Race/"
    var path: String?
    var start: Date?
    var end: Date?
    var gmtOffset: String? // "-06:00:00"

    var id: Int { key }
    var isRace: Bool { name == "Race" || name == "Sprint" }
}

struct Meeting: Identifiable, Hashable, Sendable {
    var key: Int
    var name: String
    var location: String
    var countryName: String?
    var countryCode: String?
    var circuitShortName: String?
    var sessions: [SessionRef]
    var id: Int { key }
    var start: Date? { sessions.compactMap(\.start).min() }
}

/// A car in the session, from DriverList
struct Driver: Identifiable, Hashable, Sendable {
    var num: String // racing number, the feed's key for everything
    var tla: String // "VER"
    var name: String // "Max VERSTAPPEN"
    var team: String
    var colorHex: String // "3671C6", no '#'
    var line: Int // order in the list (timing position when the list was sent)

    var id: String { num }
    var color: Color { Color(hex: colorHex) }
    /// 0...1 components for Metal
    var rgb: SIMD3<Float> {
        let v = UInt32(colorHex, radix: 16) ?? 0x888888
        return SIMD3(Float((v >> 16) & 0xff) / 255, Float((v >> 8) & 0xff) / 255, Float(v & 0xff) / 255)
    }
}

/// The board's clock: track time `trackTime` matches wall time `systemTime` and runs forward from
/// there unless paused. Epoch milliseconds.
struct LiveClock: Equatable, Sendable {
    var paused: Bool
    var systemTime: Double
    var trackTime: Double
}

struct ReplayInfo: Equatable, Sendable {
    var name: String
    var start: Double // track time of the first frame, ms
    var end: Double
    var playing: Bool
    var speed: Double
    var loadProgress: Double? // 0...1 while loading
    var origin = "F1 archive" // or "OpenF1"
    var note: String? // e.g. "loading cars"
}

/// Live from F1: the topics it has actually sent, and whether the F1 TV token went with the request
struct FeedInfo: Equatable, Sendable {
    var topics: [String]
    var withToken: Bool
}

enum SourceKind: Sendable { case none, live, replay }

enum SourceStatus: Sendable {
    case idle, connecting, connected, waiting, offline, loading, ready, error
}

/// What the store needs from whichever source is feeding it (live feed or archive replay).
/// Sources are started by the store and push into it; these are the controls back.
@MainActor
protocol FeedSource: AnyObject {
    func stop()
    func setPlaying(_ playing: Bool)
    /// Replay only: jump to this track time (ms)
    func seek(to at: Double)
    func setSpeed(_ speed: Double)
}

extension FeedSource {
    func setPlaying(_ playing: Bool) {}
    func seek(to at: Double) {}
    func setSpeed(_ speed: Double) {}
}

extension Color {
    init(hex: String) {
        let v = UInt32(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0x888888
        self.init(.sRGB, red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255, opacity: 1)
    }
}

/// Where Pit Wall keeps what it has downloaded
enum AppCaches {
    /// Pit Wall's folder in the user's Caches, unless set (the tools that check the app set their own)
    nonisolated(unsafe) static var root = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
        .appendingPathComponent("com.marcuslai.PitWall", isDirectory: true)

    /// The folder `name` in it, made if need be
    static func folder(_ name: String) -> URL? {
        guard let folder = root?.appendingPathComponent(name, isDirectory: true) else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
}
