import AppKit

// The bird on your screen: a small see-through window on top of everything.
// Pinned, it stays where you drag it and a click opens the control center.
// Following the cursor, clicks pass through it.

enum Place: String {
    case pinned, cursor, hidden
}

/// What the bird shows right now.
struct BirdShow {
    var kind = "chicken"
    var mood: Mood = .asleep
    var line = ""
    var eggs = 0
    var helpers = 0
    /// Other agents that are busy right now, as small birds of their own kind.
    var friends: [String] = []
}

final class BirdView: NSView {
    var show = BirdShow() { didSet { needsDisplay = true } }
    var tick = 0 { didSet { needsDisplay = true } }
    var onClick: (() -> Void)?
    /// Called when you let go after dragging the bird, with where its window now is.
    var onMoved: ((NSPoint) -> Void)?

    /// How big one square of the bird is drawn: 2 is small, 3 is normal.
    static var unit: CGFloat = 2
    static let bubbleHeight: CGFloat = 26
    // Small on purpose: the bird, a few eggs, and a short line. It should never be in the way.
    static var size: NSSize { NSSize(width: max(150, 63 * unit), height: CGFloat(sceneHeight) * unit + bubbleHeight) }

    private var dragFrom: NSPoint?
    private var windowFrom = NSPoint.zero
    private var didDrag = false

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        dragFrom = NSEvent.mouseLocation
        windowFrom = window?.frame.origin ?? .zero
        didDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let from = dragFrom else { return }
        let now = NSEvent.mouseLocation
        if abs(now.x - from.x) + abs(now.y - from.y) > 4 { didDrag = true }
        if didDrag { window?.setFrameOrigin(NSPoint(x: windowFrom.x + now.x - from.x, y: windowFrom.y + now.y - from.y)) }
    }

    override func mouseUp(with event: NSEvent) {
        if didDrag, let origin = window?.frame.origin { onMoved?(origin) } else { onClick?() }
        dragFrom = nil
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        ctx.setShouldAntialias(false)

        ctx.saveGState()
        ctx.translateBy(x: 0, y: BirdView.bubbleHeight)
        drawScene(ctx, unit: BirdView.unit, kind: show.kind, mood: show.mood, tick: tick, eggs: show.eggs, helpers: show.helpers, friends: show.friends)
        ctx.restoreGState()

        guard !show.line.isEmpty else { return }
        ctx.setShouldAntialias(true)
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11.5, weight: .semibold),
            .foregroundColor: NSColor(srgbRed: 0.16, green: 0.13, blue: 0.06, alpha: 1),
            .paragraphStyle: style,
        ]
        let text = show.line as NSString
        let wanted = text.size(withAttributes: attributes)
        let width = min(bounds.width - 4, ceil(wanted.width) + 16)
        let box = NSRect(x: 2, y: 2, width: width, height: 21)
        let bubble = NSBezierPath(roundedRect: box, xRadius: 7, yRadius: 7)
        NSColor(srgbRed: 1, green: 0.99, blue: 0.96, alpha: 0.97).setFill()
        bubble.fill()
        outlineColor.setStroke()
        bubble.lineWidth = 1.5
        bubble.stroke()
        text.draw(in: box.insetBy(dx: 8, dy: 3), withAttributes: attributes)
    }
}

final class Overlay {
    let panel: NSPanel
    let view = BirdView(frame: NSRect(origin: .zero, size: BirdView.size))
    var place: Place = .pinned { didSet { apply() } }
    /// Where the pinned bird's window sits. Nil until you have dragged it: then it starts in the bottom right corner.
    var pin: NSPoint? { didSet { apply() } }
    private var spot = NSPoint.zero
    private var hasSpot = false

    init() {
        panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: BirdView.size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.contentView = view
        apply()
    }

    private func apply() {
        if place == .hidden { panel.orderOut(nil) } else { panel.orderFrontRegardless() }
        panel.ignoresMouseEvents = place == .cursor
        hasSpot = false
        if place == .pinned { panel.setFrameOrigin(pinnedSpot()) }
    }

    /// Makes the bird small (2) or normal (3). It stays where it is.
    func setUnit(_ unit: CGFloat) {
        BirdView.unit = unit
        panel.setContentSize(BirdView.size)
        view.frame = NSRect(origin: .zero, size: BirdView.size)
        view.needsDisplay = true
        apply()
    }

    /// The pinned place, pulled back onto a screen if that screen is gone.
    private func pinnedSpot() -> NSPoint {
        let size = BirdView.size
        if let pin = pin, NSScreen.screens.contains(where: { $0.frame.intersects(NSRect(origin: pin, size: size)) }) { return pin }
        guard let screen = NSScreen.main else { return .zero }
        return NSPoint(x: screen.visibleFrame.maxX - size.width - 12, y: screen.visibleFrame.minY + 12)
    }

    /// Called many times a second. Only a bird that follows the cursor moves by itself.
    func glide() {
        guard place == .cursor else { return }
        let size = BirdView.size
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        var want = NSPoint(x: mouse.x + 14, y: mouse.y - size.height - 10)
        if let frame = screen?.frame {
            if want.y < frame.minY { want.y = mouse.y + 18 }
            if want.x + size.width > frame.maxX { want.x = mouse.x - size.width - 14 }
        }
        if !hasSpot { spot = want; hasSpot = true }
        spot.x += (want.x - spot.x) * 0.2
        spot.y += (want.y - spot.y) * 0.2
        panel.setFrameOrigin(NSPoint(x: spot.x.rounded(), y: spot.y.rounded()))
    }
}
