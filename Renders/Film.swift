import AppKit
import SwiftUI

/// The README's films of a replay, as numbered PNGs, 12 a second. Scripts/readme-pictures.sh draws
/// them and puts them in docs/media.
///
/// - `tour`: the whole board, then in to four of its panels with a title on each, and out again.
/// - `track`: the map alone, tilting into 3D, then following Hamilton.
///
/// The race goes on at its own speed throughout, and the map's camera moves are the app's own.
@MainActor
enum Film: String {
    case tour, track

    static let rate = 12.0
    /// The map's camera takes about half a second to get anywhere. A film is easier to follow slower,
    /// except while it follows a car, which would run away from it.
    private func mapPace(at time: Double) -> Double {
        guard self == .track else { return 0.4 }
        return 0.4 + 0.6 * min(max((time - Track.follows.lowerBound) / 1.6, 0), 1) * (time < Track.follows.upperBound ? 1 : 0)
    }

    func draw(to folder: URL, part: Int, of parts: Int) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let store = PitwallStore(account: F1Account(keychain: false))
        try Race.open(in: store)
        guard let replay = store.replay else { throw ShotError("The replay didn't load") }
        let board = self == .tour
        let offscreen = Offscreen(try (board ? Shot.board : .map).view(store), size: board ? Tour.board : CGSize(width: 900, height: 506), titled: board)
        if board { waitForClips(store, first: 5) }
        _ = try offscreen.image()
        offscreen.mapSeconds = 0

        if board, part == 0 {
            try Tour.rests.map(String.init).joined(separator: "\n").write(to: folder.appendingPathComponent("rests.txt"), atomically: true, encoding: .utf8)
        }

        // Each part is a run of frames with the map at rest at both ends, so it can start on its own
        let cuts = board ? Tour.cuts : [0, Track.length]
        guard parts == cuts.count - 1 else { throw ShotError("\(rawValue) comes in \(cuts.count - 1) parts") }
        for frame in Int(cuts[part] * Self.rate)..<Int(cuts[part + 1] * Self.rate) {
            let time = Double(frame) / Self.rate, before = time - 1 / Self.rate
            for (at, move) in board ? Tour.moves : Track.moves where at > before && at <= time {
                if let map = offscreen.map { move(map) }
            }
            if let map = offscreen.map { map.rotate(dx: board ? Tour.turn(at: time) : Track.turn(at: time), dy: 0) }
            offscreen.mapSeconds = mapPace(at: time) / Self.rate
            store.seek(to: replay.start + (Race.moment + time) * 1000)
            RunLoop.main.run(until: Date().addingTimeInterval(0.09))
            let picture = try offscreen.capture()
            let image = board ? try Tour.framed(picture, at: time) : picture
            guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { throw ShotError("Couldn't make the PNG") }
            try png.write(to: folder.appendingPathComponent(String(format: "%03d.png", frame)))
        }
    }
}

/// The board with a number on each part, for the README's list of what they are
@MainActor
enum Numbered {
    /// In the board's points, from its top left
    private static let places: [CGPoint] = [
        CGPoint(x: 118, y: 68), CGPoint(x: 1010, y: 84), CGPoint(x: 1120, y: 592), CGPoint(x: 1570, y: 588),
        CGPoint(x: 1405, y: 747), CGPoint(x: 260, y: 640), CGPoint(x: 566, y: 25), CGPoint(x: 900, y: 975),
    ]

    /// `large`: for a phone, where the picture is a quarter of the size
    static func draw(large: Bool) throws -> CGImage {
        let board = try Shot.board.draw(size: Tour.board)
        guard let space = board.colorSpace,
              let context = CGContext(data: nil, width: board.width, height: board.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { throw ShotError("Couldn't make the picture") }
        context.draw(board, in: CGRect(x: 0, y: 0, width: board.width, height: board.height))
        context.scaleBy(x: CGFloat(board.width) / Tour.board.width, y: CGFloat(board.width) / Tour.board.width)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        for (i, place) in places.enumerated() {
            let radius: CGFloat = large ? 58 : 25, inside = CGRect(origin: .zero, size: Tour.board).insetBy(dx: radius, dy: radius)
            let at = CGPoint(x: min(max(place.x, inside.minX), inside.maxX), y: Tour.board.height - min(max(place.y, inside.minY), inside.maxY))
            func dot(_ radius: CGFloat) -> NSBezierPath { NSBezierPath(ovalIn: CGRect(x: at.x - radius, y: at.y - radius, width: radius * 2, height: radius * 2)) }
            context.setShadow(offset: .zero, blur: 24, color: NSColor.black.cgColor)
            NSColor(red: 0.88, green: 0.02, blue: 0, alpha: 1).setFill()
            dot(radius).fill()
            context.setShadow(offset: .zero, blur: 0, color: nil)
            NSColor.white.setFill()
            dot(radius * 0.88).fill()
            let text = NSAttributedString(string: "\(i + 1)", attributes: [.font: F1Font.ns(radius * 1.08, .black), .foregroundColor: NSColor(white: 0.06, alpha: 1)])
            let size = text.size()
            text.draw(at: CGPoint(x: at.x - size.width / 2, y: at.y - size.height / 2 + 1))
        }
        NSGraphicsContext.restoreGraphicsState()
        guard let image = context.makeImage() else { throw ShotError("Couldn't draw the picture") }
        return image
    }
}

@MainActor
private enum Track {
    static let length = 11.0
    static let follows = 3.8..<8.4
    static let moves: [(Double, (MapController) -> Void)] = [
        (0.8, wholeIn3D), (follows.lowerBound, { $0.toggleFollow(); $0.zoom(by: 0.3) }),
        (follows.upperBound, { $0.toggleFollow(); wholeIn3D($0) }), (9.4, { $0.setPreset(.top) }),
    ]
    /// Far enough back for both ends of the circuit
    static func wholeIn3D(_ map: MapController) {
        map.setPreset(.threeD)
        map.zoom(by: 0.6)
    }
    /// Points of right-drag in a frame: slowly one way, then back to where it began
    static func turn(at time: Double) -> Double {
        switch time {
        case 0.8..<8.4: 0.4
        case 8.4..<10.2: -0.4 * (8.4 - 0.8) / (10.2 - 8.4)
        default: 0
        }
    }
}

@MainActor
private enum Tour {
    struct Stop {
        var title = "", detail = ""
        /// What fills the picture, in the board's points
        var shows: CGRect
        var stays: Double
    }

    static let board = CGSize(width: 1600, height: 1000)
    private static let output = CGSize(width: 1280, height: 800)
    private static let flight = 0.9
    static let stops = [
        Stop(title: "One board, one clock", detail: "Live, or any session of the season replayed", shows: CGRect(origin: .zero, size: board), stays: 1.8),
        Stop(title: "Timing tower", detail: "Who is where, and by how much", shows: CGRect(x: 0, y: 48, width: 712, height: 445), stays: 2.4),
        Stop(title: "Track map", detail: "Every car, on the circuit to scale", shows: CGRect(x: 684, y: 28, width: 916, height: 572.5), stays: 3.4),
        Stop(title: "Telemetry", detail: "What two drivers are doing, right now", shows: CGRect(x: 704, y: 556, width: 640, height: 400), stays: 2.4),
        Stop(title: "Race control", detail: "Flags, penalties and deleted laps", shows: CGRect(x: 0, y: 512, width: 704, height: 440), stays: 2.0),
        Stop(shows: CGRect(origin: .zero, size: board), stays: 1.0),
    ]
    /// When each stop is reached
    private static let starts: [Double] = stops.indices.map { i in stops[..<i].reduce(0) { $0 + $1.stays + flight } }
    static let cuts: [Double] = [0, starts[1] + 1, starts[3] + 1, starts[5] - 0.9, starts[5] + stops[5].stays]
    /// The first frame at each stop, and one halfway through the map's, where the picture keeps
    /// changing: the script starts afresh at these, so that nothing of the flight is left behind
    static let rests = (starts.dropFirst() + [starts[2] + stops[2].stays / 2]).map { Int(($0 * Film.rate).rounded(.up)) }.sorted()
    static let moves: [(Double, (MapController) -> Void)] = [
        (starts[2] - flight * 0.4, Track.wholeIn3D), (starts[2] + stops[2].stays, { $0.setPreset(.top) }),
    ]

    static func turn(at time: Double) -> Double {
        let from = starts[2], to = from + stops[2].stays
        if time >= from, time < to { return 0.45 }
        // Back while the camera flies off, before it can be seen
        return time >= to && time < to + flight ? -0.45 * stops[2].stays / flight : 0
    }

    static func framed(_ picture: CGImage, at time: Double) throws -> CGImage {
        let i = starts.lastIndex { $0 <= time } ?? 0, stop = stops[i]
        let leaving = max(0, time - starts[i] - stop.stays) / flight
        let next = stops[min(i + 1, stops.count - 1)]
        // The view is drawn with 16 bits a colour, so that averaging many pictures doesn't darken it
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let view = CGContext(data: nil, width: Int(output.width), height: Int(output.height), bitsPerComponent: 16, bytesPerRow: 0, space: space,
                                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder16Little.rawValue),
              let context = CGContext(data: nil, width: Int(output.width), height: Int(output.height), bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { throw ShotError("Couldn't make a frame") }
        // A moving camera blurs, as a real one does while its shutter is open
        let pictures = leaving > 0 ? 24 : 1
        view.interpolationQuality = leaving > 0 ? .medium : .high
        for i in 0..<pictures {
            let shows = between(stop.shows, next.shows, max(0, leaving - 0.4 / Film.rate / flight * Double(i) / Double(pictures)))
            let zoom = output.width / shows.width
            view.setAlpha(1 / CGFloat(i + 1))
            // The board's points go down from the top; the context's go up from the bottom
            view.draw(picture, in: CGRect(x: -shows.minX * zoom, y: output.height - (board.height - shows.minY) * zoom, width: board.width * zoom, height: board.height * zoom))
        }
        guard let seen = view.makeImage() else { throw ShotError("Couldn't draw a frame") }
        context.draw(seen, in: CGRect(origin: .zero, size: output))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        // The captions are laid out for a picture 1440 wide
        context.scaleBy(x: output.width / 1440, y: output.width / 1440)
        title(stop, shown: leaving == 0 ? 1 : 1 - leaving / 0.35)
        title(next, shown: (leaving - 0.65) / 0.35)
        NSGraphicsContext.restoreGraphicsState()
        guard let image = context.makeImage() else { throw ShotError("Couldn't draw a frame") }
        return image
    }

    private static func between(_ a: CGRect, _ b: CGRect, _ t: Double) -> CGRect {
        let e = t * t * t * (t * (t * 6 - 15) + 10)
        func mix(_ x: CGFloat, _ y: CGFloat) -> CGFloat { x + (y - x) * e }
        return CGRect(x: mix(a.minX, b.minX), y: mix(a.minY, b.minY), width: mix(a.width, b.width), height: mix(a.height, b.height))
    }

    /// A caption at the bottom left, like the ones on the broadcast
    private static func title(_ stop: Stop, shown: Double) {
        guard shown > 0, !stop.title.isEmpty else { return }
        let alpha = min(1, shown)
        let title = NSAttributedString(string: stop.title, attributes: [.font: F1Font.ns(43, .bold), .foregroundColor: NSColor.white.withAlphaComponent(alpha)])
        let detail = NSAttributedString(string: stop.detail, attributes: [.font: F1Font.ns(27), .foregroundColor: NSColor(white: 0.8, alpha: alpha)])
        let width = max(title.size().width, detail.size().width) + 72
        let plate = CGRect(x: 44 - (1 - alpha) * 24, y: 44, width: width, height: 132)
        NSColor(red: 0.05, green: 0.05, blue: 0.06, alpha: alpha).setFill()
        plate.fill(using: .sourceOver)
        NSColor(red: 0.88, green: 0.02, blue: 0, alpha: alpha).setFill()
        CGRect(x: plate.minX, y: plate.minY, width: 10, height: plate.height).fill(using: .sourceOver)
        title.draw(at: CGPoint(x: plate.minX + 36, y: plate.minY + 52))
        detail.draw(at: CGPoint(x: plate.minX + 36, y: plate.minY + 14))
    }
}
