import CoreGraphics
import Foundation

/// The arithmetic of the Video window: where it opens, and the size that fits its picture.
/// Apart from the windows themselves so that it can be checked with numbers alone.
enum VideoWindowGeometry {
    /// The smallest picture the window shows: playing on this Mac, and while casting, when it
    /// holds a silent copy of the picture over the casting controls. The window's own minimum
    /// (`keepBarVisible`) and where it opens (`VideoWindowOrder.placeOnOpening`) both go by these.
    static let pictureMinimum = CGSize(width: 480, height: 270)
    static let castingPictureMinimum = CGSize(width: 320, height: 140)

    /// Where a Video window the person hasn't placed opens, from the user's screenshot of their
    /// own arrangement (2026-12-12): over the main window's lower left, sticking out `overhang`
    /// points past its left edge, its bottom `aboveBottom` points up from the main window's,
    /// just above the playback bar's timeline. It covers the start of the list and the foot of
    /// the sidebar, and leaves the details panel, the playback bar and the toolbar in view.
    /// From 2026-11-20 it opened beside the main window instead (right, left, below or above,
    /// made smaller to fit). At its own size unless the screen itself is too small for it, then
    /// smaller, keeping its shape and not under `minimum`; always on the screen. Rectangles are
    /// the screen's, y upwards; `screen` is the part free of menu bar and Dock.
    static func place(size: CGSize, minimum: CGSize, over main: CGRect, on screen: CGRect,
                      overhang: CGFloat = 101, aboveBottom: CGFloat = 69) -> CGRect {
        guard size.width > 0, size.height > 0 else { return CGRect(origin: main.origin, size: size) }
        let least = CGSize(width: min(minimum.width, size.width), height: min(minimum.height, size.height))
        let fits = min(1, screen.width / size.width, screen.height / size.height)
        let scale = max(fits, least.width / size.width, least.height / size.height)
        let fitted = CGSize(width: (size.width * scale).rounded(.down), height: (size.height * scale).rounded(.down))
        var frame = CGRect(x: main.minX - overhang, y: main.minY + aboveBottom, width: fitted.width, height: fitted.height)
        // A main window near the screen's edge (or hanging off it) would take it off the screen.
        frame.origin.x = max(screen.minX, min(frame.minX, screen.maxX - frame.width))
        frame.origin.y = max(screen.minY, min(frame.minY, screen.maxY - frame.height))
        return frame
    }

    /// The main window grown to `height`, keeping its top edge, once, for a window kept from an
    /// earlier version too short to show a film's Play button under its poster (the user's
    /// request, 2026-12-12). Never taller than the screen, and moved up onto it when growing
    /// down would take its foot off it. A window already that tall is left as it is.
    static func grown(_ frame: CGRect, toHeight height: CGFloat, on screen: CGRect) -> CGRect {
        guard frame.height < height - 0.5 else { return frame }
        let wanted = min(height, screen.height)
        guard wanted > frame.height + 0.5 else { return frame }
        var grown = CGRect(x: frame.minX, y: frame.maxY - wanted, width: frame.width, height: wanted)
        if grown.minY < screen.minY { grown.origin.y = screen.minY }
        return grown
    }

    /// Whether a window at `frame` is off every screen, or more than half of it is (a display
    /// since unplugged, or one smaller now). `screens` are the screens' whole frames.
    static func isMostlyOffScreen(_ frame: CGRect, screens: [CGRect]) -> Bool {
        guard frame.width > 0, frame.height > 0 else { return false }
        let shown = screens.reduce(CGFloat(0)) { sum, screen in
            let part = frame.intersection(screen)
            return part.isNull ? sum : sum + part.width * part.height
        }
        return shown < frame.width * frame.height / 2
    }

    /// The room below the title bar that shows a picture of `shape` (its width over its
    /// height) with nothing beside it, in a window `width` wide with a bar `bar` high under
    /// the picture. Never under the picture's `minimum`; a film too wide for the smallest
    /// picture gets a wider window instead. Kept within `most` where the minimum allows, the
    /// shape held by giving up width.
    static func room(forShape shape: CGFloat, width: CGFloat, bar: CGFloat, minimum: CGSize, most: CGSize) -> CGSize {
        guard shape.isFinite, shape > 0, width.isFinite else {
            return CGSize(width: max(width.isFinite ? width : 0, minimum.width), height: minimum.height + bar)
        }
        var w = max(width, minimum.width)
        var h = w / shape
        if h < minimum.height { h = minimum.height; w = h * shape }
        if w > most.width, most.width >= minimum.width, most.width / shape >= minimum.height {
            w = most.width; h = w / shape
        }
        if h + bar > most.height, most.height - bar >= minimum.height, (most.height - bar) * shape >= minimum.width {
            h = most.height - bar; w = h * shape
        }
        return CGSize(width: w.rounded(), height: h.rounded() + bar)
    }
}
