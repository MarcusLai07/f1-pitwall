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
  for the README:   numbered numbered-large (the board with a number on each part)
  The size is in points (the image has twice as many pixels); each panel has one of its own.
"""

MainActor.assumeIsolated {
    do {
        let args = CommandLine.arguments
        let film = args.count == 6 && args[1] == "film" ? Film(rawValue: args[2]) : nil
        guard film != nil || args.count == 3 || args.count == 4 else { throw ShotError(usage) }
        let shot = Shot(rawValue: args[1]), numbered = ["numbered", "numbered-large"].contains(args[1])
        guard film != nil || shot != nil || numbered else { throw ShotError(usage) }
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

        if let film {
            // Films are drawn in parts, side by side: Scripts/readme-pictures.sh
            guard let part = Int(args[4]), let parts = Int(args[5]), 0..<parts ~= part else { throw ShotError(usage) }
            try film.draw(to: URL(fileURLWithPath: args[3], isDirectory: true), part: part, of: parts)
            exit(0)
        }
        guard let image = try numbered ? Numbered.draw(large: args[1] == "numbered-large") : shot?.draw(size: size) else { throw ShotError(usage) }
        guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { throw ShotError("Couldn't make the PNG") }
        try png.write(to: URL(fileURLWithPath: args[2]))
        print("\(args[2]): \(image.width) × \(image.height)")
        exit(0)
    } catch {
        say(error.localizedDescription)
        exit(1)
    }
}
