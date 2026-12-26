import AppKit
import SwiftUI

/// Draws its text at the picture's scale, not the main display's: the same image whatever is plugged in
private final class SharpWindow: NSWindow {
    override var backingScaleFactor: CGFloat { Offscreen.scale }
}

/// A view in a window that's never put on screen, and a picture of it
@MainActor
final class Offscreen {
    fileprivate static let scale: CGFloat = 2
    private let window: NSWindow

    /// `size`: nil for a view that sizes itself. `titled`: with the window's buttons, as the board has.
    init(_ view: AnyView, size: CGSize?, titled: Bool) {
        let frame = CGRect(origin: .zero, size: size ?? CGSize(width: 800, height: 800))
        window = SharpWindow(contentRect: frame, styleMask: titled ? [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView] : [.borderless],
                          backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        if titled {
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
        } else {
            window.isOpaque = false
            window.backgroundColor = .clear
        }
        let host = NSHostingView(rootView: view.font(.f1(size: 13)).environment(\.colorScheme, .dark))
        host.frame = frame
        window.contentView = host
        selfSized = size == nil
    }

    private let selfSized: Bool

    /// For a film: how far the map's camera moves on in each picture, in seconds. Nil goes to the end.
    var mapSeconds: Double?
    var map: MapController? { window.contentView.flatMap { views(in: $0).compactMap { $0 as? MapMTKView }.first?.controller } }

    /// The picture, once it has stopped changing: rows slide in and lists fill for a moment first
    func image() throws -> CGImage {
        var last: Data?
        for _ in 0..<40 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.5))
            if selfSized, let fit = window.contentView?.fittingSize, fit != window.contentView?.frame.size { window.setContentSize(fit) }
            let image = try capture()
            let pixels = image.dataProvider?.data as Data?
            if pixels != nil, pixels == last { return image }
            last = pixels
        }
        throw ShotError("It was still changing after 20 s")
    }

    /// The picture as it is now
    func capture() throws -> CGImage {
        guard let content = window.contentView, let root = content.superview, let layer = root.layer else { throw ShotError("No window to draw") }
        root.layoutSubtreeIfNeeded()
        root.displayIfNeeded()
        // A layer Metal draws into comes out empty here: lay the map's own picture over it
        let map = try views(in: root).compactMap { $0 as? MapMTKView }.first.map(picture)
        defer { map?.removeFromSuperlayer() }
        let width = Int(root.bounds.width * Self.scale), height = Int(root.bounds.height * Self.scale)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { throw ShotError("Couldn't make a \(width) × \(height) image") }
        context.scaleBy(x: Self.scale, y: Self.scale)
        layer.render(in: context)
        guard let image = context.makeImage() else { throw ShotError("Couldn't draw the view") }
        return image
    }

    private func picture(of view: MapMTKView) throws -> CALayer {
        let size = CGSize(width: view.bounds.width * Self.scale, height: view.bounds.height * Self.scale)
        guard let image = view.controller?.snapshot(size, scale: Self.scale, after: mapSeconds) else {
            throw ShotError("The map didn't draw")
        }
        let layer = CALayer()
        layer.frame = view.bounds
        layer.contents = image
        view.layer?.addSublayer(layer)
        return layer
    }

    private func views(in view: NSView) -> [NSView] { [view] + view.subviews.flatMap(views) }
}
