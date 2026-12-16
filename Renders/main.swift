import AppKit
import SwiftUI

// Draws a panel, the whole board or the track map to a PNG, with no window on screen and no focus
// taken, so a change on screen can be checked without launching Pit Wall. Run it with
// Scripts/shot.sh, which says what it can draw.
//
// The board is a replay of the 2026 Abu Dhabi Grand Prix, paused 40:40 in with Hamilton and
// Leclerc picked. OpenF1 sends it once (about 30 requests, at its free limits) and it's kept in
// this tool's own folder in Caches. It's always signed out and never asks for the Keychain.

let usage = """
usage: Scripts/shot.sh <panel> <out.png> [WIDTHxHEIGHT]
  the board:        \(Shot.ofTheRace.map(\.rawValue).joined(separator: " "))
  with live data:   \(Shot.live.map(\.rawValue).joined(separator: " "))
  The size is in points (the image has twice as many pixels); each panel has one of its own.
"""

MainActor.assumeIsolated {
    do {
        let args = CommandLine.arguments
        guard args.count == 3 || args.count == 4, let shot = Shot(rawValue: args[1]) else { throw ShotError(usage) }
        var size: CGSize?
        if args.count == 4 {
            let parts = args[3].split(separator: "x").compactMap { Double($0) }
            guard parts.count == 2, parts.allSatisfy({ $0 >= 50 && $0 <= 4000 }) else { throw ShotError(usage) }
            size = CGSize(width: parts[0], height: parts[1])
        }
        _ = NSApplication.shared
        // No Dock icon, no menu bar, and nothing that can come to the front
        NSApp.setActivationPolicy(.prohibited)
        // Scripts/shot.sh runs this from the repo's root
        let resources = URL(fileURLWithPath: "PitWall/Resources", isDirectory: true)
        F1Font.register(folder: resources.appendingPathComponent("Fonts"))
        Circuits.baseURL = resources.appendingPathComponent("Circuits")
        AppCaches.root = AppCaches.root?.deletingLastPathComponent().appendingPathComponent("com.marcuslai.PitWall.Renders", isDirectory: true)

        let image = try shot.draw(size: size)
        guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { throw ShotError("Couldn't make the PNG") }
        try png.write(to: URL(fileURLWithPath: args[2]))
        print("\(args[2]): \(image.width) × \(image.height)")
        exit(0)
    } catch {
        FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
        exit(1)
    }
}
