import Foundation

// "This weekend" for the race brief: Pirelli's prescriptions (compounds, pressures, stint limit),
// the event's rules, grid drops and the stewards' decisions. Scripts/update-weekend.mjs builds
// them from the FIA's event documents. A GitHub Action checks those every 15 min and publishes on
// this repo's `weekend-data` branch when something changed. Ported from the browser extension's
// src/drawer/weekendBrief.ts and the nominations half of its src/drawer/raceWeather.ts.

enum BriefFeed {
    static let url = URL(string: "https://raw.githubusercontent.com/MarcusLai07/f1-pitwall/weekend-data/weekend.json")!
    /// Pirelli's nominations, kept by hand in this repo (data/nominations.json, Scripts/update-nominations.mjs)
    static let nominationsURL = URL(string: "https://raw.githubusercontent.com/MarcusLai07/f1-pitwall/main/data/nominations.json")!
    /// How often the weekend data is read again while the brief is open
    static let refresh: TimeInterval = 10 * 60
}

struct BriefDoc: Equatable, Sendable {
    var num: Int?
    var title: String
    var url: String
    /// Epoch ms
    var published: Double?

    init(num: Int?, title: String, url: String, published: Double?) {
        self.num = num
        self.title = title
        self.url = url
        self.published = published
    }

    init?(_ j: JSON?) {
        guard let j, let url = j["url"]?.string else { return nil }
        num = j["num"]?.int
        title = j["title"]?.string ?? ""
        self.url = url
        published = j["published"]?.string.flatMap(OpenF1.ms)
    }

    /// Published by `at` (epoch ms), or no date to tell
    func out(by at: Double?) -> Bool {
        guard let at, let published else { return true }
        return published <= at
    }
}

struct BriefTyreRules: Equatable, Sendable {
    var hard: String
    var medium: String
    var soft: String
    var mandatory: [String]
    var q3: String?
    var pressures: (front: Double, rear: Double)?
    var stintCap: Int?
    var doc: BriefDoc

    init?(_ j: JSON?) {
        guard let j, let hard = j["hard"]?.string, let medium = j["medium"]?.string, let soft = j["soft"]?.string,
              let doc = BriefDoc(j["doc"]) else { return nil }
        self.hard = hard
        self.medium = medium
        self.soft = soft
        mandatory = j["mandatory"]?.list.compactMap(\.string) ?? []
        q3 = j["q3"]?.string
        if let f = j["pressures"]?["front"]?.double, let r = j["pressures"]?["rear"]?.double { pressures = (f, r) }
        stintCap = j["stintCap"]?.int
        self.doc = doc
    }

    static func == (a: BriefTyreRules, b: BriefTyreRules) -> Bool {
        a.hard == b.hard && a.medium == b.medium && a.soft == b.soft && a.mandatory == b.mandatory && a.q3 == b.q3
            && a.pressures?.front == b.pressures?.front && a.pressures?.rear == b.pressures?.rear && a.stintCap == b.stintCap && a.doc == b.doc
    }
}

enum BriefStewardKind: String, Sendable {
    case grid, penalty, fine, reprimand, warning, cleared, info
    case lapsDeleted = "laps-deleted"
}

enum BriefGridKind: String, Sendable {
    case places, back, pitlane
}

struct BriefStewardEntry: Equatable, Identifiable, Sendable {
    var doc: BriefDoc
    var cars: [String]
    var car: String?
    var driver: String?
    var code: String?
    var session: String?
    var fact: String?
    var decision: String?
    var kind: BriefStewardKind
    var label: String
    var id: String { doc.url }

    init?(_ j: JSON) {
        guard let doc = BriefDoc(j) else { return nil }
        self.doc = doc
        cars = j["cars"]?.list.compactMap(\.string) ?? []
        car = j["car"]?.string
        driver = j["driver"]?.string
        code = j["code"]?.string
        session = j["session"]?.string
        fact = j["fact"]?.string
        decision = j["decision"]?.string
        kind = j["kind"]?.string.flatMap(BriefStewardKind.init(rawValue:)) ?? .info
        label = j["label"]?.string ?? ""
    }
}

struct BriefGridDrop: Equatable, Identifiable, Sendable {
    var kind: BriefGridKind
    var places: Int?
    var car: String?
    var driver: String?
    var code: String?
    var fact: String?
    var decision: String?
    var num: Int?
    var url: String
    /// Set when the penalty was handed down at the previous event
    var fromEvent: String?
    var id: String { url + (fromEvent ?? "") }

    init?(_ j: JSON) {
        guard let url = j["url"]?.string else { return nil }
        kind = j["kind"]?.string.flatMap(BriefGridKind.init(rawValue:)) ?? .places
        places = j["places"]?.int
        car = j["car"]?.string
        driver = j["driver"]?.string
        code = j["code"]?.string
        fact = j["fact"]?.string
        decision = j["decision"]?.string
        num = j["num"]?.int
        self.url = url
    }

    /// "−5 places", "back of the grid", "pit lane start"
    var penaltyText: String {
        switch kind {
        case .places: "−\(places ?? 0) places"
        case .back: "back of the grid"
        case .pitlane: "pit lane start"
        }
    }
}

struct BriefRuleNote: Equatable, Sendable {
    var tag: String
    var title: String
    var body: String
    var doc: Int?
}

struct BriefPendingDoc: Equatable, Identifiable, Sendable {
    var doc: BriefDoc
    var cars: [String]
    var id: String { doc.url }
}

struct BriefEvent: Equatable, Sendable {
    var name: String
    var docsUrl: String
    var tyres: BriefTyreRules?
    var notes: BriefDoc?
    var noteSections: [String]
    var puReport: BriefDoc?
    var stewards: [BriefStewardEntry]
    var pending: [BriefPendingDoc]
    var grid: [BriefGridDrop]
    var nextRaceGrid: [BriefGridDrop]
    var rules: [BriefRuleNote]
    var documents: [BriefDoc]
    var lastDocAt: Double?

    init?(_ j: JSON) {
        guard let name = j["name"]?.string else { return nil }
        self.name = name
        docsUrl = j["docsUrl"]?.string ?? ""
        tyres = BriefTyreRules(j["tyres"])
        notes = BriefDoc(j["notes"]?["doc"])
        noteSections = j["notes"]?["sections"]?.list.compactMap(\.string) ?? []
        puReport = BriefDoc(j["puReport"])
        stewards = j["stewards"]?.list.compactMap(BriefStewardEntry.init) ?? []
        pending = j["pending"]?.list.compactMap { p in BriefDoc(p).map { BriefPendingDoc(doc: $0, cars: p["cars"]?.list.compactMap(\.string) ?? []) } } ?? []
        grid = j["grid"]?.list.compactMap(BriefGridDrop.init) ?? []
        nextRaceGrid = j["nextRaceGrid"]?.list.compactMap(BriefGridDrop.init) ?? []
        rules = j["rules"]?.list.compactMap { r in
            guard let title = r["title"]?.string else { return nil }
            return BriefRuleNote(tag: r["tag"]?.string ?? "", title: title, body: r["body"]?.string ?? "", doc: r["doc"]?.int)
        } ?? []
        documents = j["documents"]?.list.compactMap(BriefDoc.init) ?? []
        lastDocAt = j["lastDocAt"]?.string.flatMap(OpenF1.ms)
    }

    /// The event as it stood at `at` (epoch ms): only what the FIA had published by then, so a
    /// replay shows the brief as it was at that point of the weekend and gives nothing away.
    /// Nil when nothing was out yet.
    func asOf(_ at: Double?) -> BriefEvent? {
        guard let at else { return self }
        var e = self
        // Grid drops carry no date of their own: their decision document has one
        let dated = Dictionary((stewards.map(\.doc) + documents).compactMap { d in d.published.map { (d.url, $0) } }, uniquingKeysWith: min)
        let gridOut = { (g: BriefGridDrop) in dated[g.url].map { $0 <= at } ?? true }
        e.documents = documents.filter { $0.out(by: at) }
        e.stewards = stewards.filter { $0.doc.out(by: at) }
        e.pending = pending.filter { $0.doc.out(by: at) }
        e.grid = grid.filter(gridOut)
        e.nextRaceGrid = nextRaceGrid.filter(gridOut)
        if let t = tyres, !t.doc.out(by: at) { e.tyres = nil }
        if let n = notes, !n.out(by: at) {
            e.notes = nil
            e.noteSections = []
        }
        if let p = puReport, !p.out(by: at) { e.puReport = nil }
        let shown = Set(e.documents.compactMap(\.num))
        e.rules = rules.filter { r in r.doc.map { shown.contains($0) } ?? true }
        e.lastDocAt = (e.documents + e.stewards.map(\.doc)).compactMap(\.published).max()
        if e.documents.isEmpty && e.stewards.isEmpty && e.tyres == nil && e.notes == nil { return nil }
        return e
    }
}

struct BriefWeekendData: Equatable, Sendable {
    var generatedAt: Double?
    var season: Int
    /// Newest first
    var events: [BriefEvent]

    static func parse(_ data: Data) -> BriefWeekendData? {
        guard let j = try? JSON.parse(data), let season = j["season"]?.int, case .array(let list)? = j["events"] else { return nil }
        return BriefWeekendData(generatedAt: j["generatedAt"]?.string.flatMap(OpenF1.ms), season: season, events: list.compactMap(BriefEvent.init))
    }
}

// MARK: - Matching an FIA event to a meeting

/// What the brief matches the FIA's events against
struct BriefMeetingRef: Equatable, Sendable {
    var season: Int
    var name: String
    var location: String
    var circuit: String?
    /// Race start, epoch ms: bounds how far back a previous event's penalties carry
    var raceStart: Double?
}

struct BriefEventMatch: Equatable, Sendable {
    var event: BriefEvent?
    /// Grid drops for this meeting's race: its own, plus any carried from the previous event
    var grid: [BriefGridDrop] = []
    var updatedAt: Double?
}

enum BriefMatch {
    /// Lowercased, accents and extra spaces gone
    static func norm(_ s: String?) -> String {
        (s ?? "").folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// The FIA names some events differently ("São Paulo Grand Prix" for the Brazilian GP), so a
    /// match on the meeting's own name or its location in the FIA name will do
    static func sameEvent(_ fiaName: String, _ m: BriefMeetingRef) -> Bool {
        let f = norm(fiaName)
        let location = norm(m.location), circuit = norm(m.circuit)
        return f == norm(m.name) || (!location.isEmpty && f.contains(location)) || (!circuit.isEmpty && f.contains(circuit))
    }

    /// This meeting's event and grid drops, as they stood at `at` (nil: everything)
    static func match(_ d: BriefWeekendData?, _ m: BriefMeetingRef?, at: Double?) -> BriefEventMatch {
        guard let d, let m, d.season == m.season else { return BriefEventMatch() }
        var event: BriefEvent?
        var previous: BriefEvent?
        if let i = d.events.firstIndex(where: { sameEvent($0.name, m) }) {
            event = d.events[i].asOf(at)
            previous = i + 1 < d.events.count ? d.events[i + 1] : nil
        } else if let last = d.events.first, let lastAt = last.lastDocAt {
            // This meeting's documents aren't out yet: the latest event is the one before it, as
            // long as it really was recent (not last season's finale)
            if m.raceStart.map({ lastAt < $0 && $0 - lastAt < 21 * 86_400_000 }) ?? true { previous = last }
        }
        let carried = (previous?.asOf(at)?.nextRaceGrid ?? []).map { g -> BriefGridDrop in
            var g = g
            g.fromEvent = previous?.name
            return g
        }
        return BriefEventMatch(event: event, grid: (event?.grid ?? []) + carried, updatedAt: d.generatedAt)
    }
}

// MARK: - BriefCompounds

struct BriefCompounds: Equatable, Sendable {
    enum Source: Sendable { case fia, list }
    var hard: String
    var medium: String
    var soft: String
    /// The FIA's copy of Pirelli's prescriptions, or the hand-kept list
    var source: Source

    /// "Pirelli's three softest"
    var rangeName: String {
        if hard == "C1" && medium == "C2" && soft == "C3" { return "Pirelli's three hardest" }
        if hard == "C3" && medium == "C4" && soft == "C5" { return "Pirelli's three softest" }
        return "Hard · medium · soft"
    }
}

enum BriefNominations {
    /// The nomination for a race, by season and then race city (data/nominations.json). Cities
    /// are matched against each of `names` (location, meeting name, circuit).
    static func find(_ data: Data, season: Int, names: [String]) -> BriefCompounds? {
        guard let doc = try? JSON.parse(data), let byCity = doc[String(season)]?.object else { return nil }
        for name in names.map(BriefMatch.norm) where !name.isEmpty {
            for (city, n) in byCity {
                let c = BriefMatch.norm(city)
                guard c == name || name.contains(c),
                      let hard = n["hard"]?.string, let medium = n["medium"]?.string, let soft = n["soft"]?.string else { continue }
                return BriefCompounds(hard: hard, medium: medium, soft: soft, source: .list)
            }
        }
        return nil
    }
}
