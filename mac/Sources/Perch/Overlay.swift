import AppKit

// The bird on your screen: a small see-through window that sits on top of everything,
// never takes a click, and either follows your cursor or sits at the top of the screen.

enum Place: String {
    case cursor, window, top, corner, hidden
}

/// What the bird shows right now.
struct BirdShow {
    var kind = "chicken"
    var mood: Mood = .asleep
    var line = ""
    var eggs = 0
    var helpers = 0
}

final class BirdView: NSView {
    var show = BirdShow() { didSet { needsDisplay = true } }
    var tick = 0 { didSet { needsDisplay = true } }

    static let unit: CGFloat = 3
    static let bubbleHeight: CGFloat = 30
    static let size = NSSize(width: CGFloat(sceneWidth) * unit, height: CGFloat(sceneHeight) * unit + bubbleHeight)

    /// Called when the bird is clicked (only possible while it sits still).
    var onClick: (() -> Void)?

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func mouseDown(with event: NSEvent) { onClick?() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        ctx.setShouldAntialias(false)

        ctx.saveGState()
        ctx.translateBy(x: 0, y: BirdView.bubbleHeight)
        drawScene(ctx, unit: BirdView.unit, kind: show.kind, mood: show.mood, tick: tick, eggs: show.eggs, helpers: show.helpers)
        ctx.restoreGState()

        guard !show.line.isEmpty else { return }
        ctx.setShouldAntialias(true)
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12, weight: .semibold),
            .foregroundColor: NSColor(srgbRed: 0.16, green: 0.13, blue: 0.06, alpha: 1),
            .paragraphStyle: style,
        ]
        let text = show.line as NSString
        let wanted = text.size(withAttributes: attributes)
        let width = min(bounds.width - 4, ceil(wanted.width) + 16)
        let box = NSRect(x: 2, y: 3, width: width, height: 22)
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
    var place: Place = .cursor { didSet { apply() } }
    /// The open chat's window, measured from the top left of the main display. Nil when no AI app is in front.
    var chatFrame: CGRect?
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
        panel.ignoresMouseEvents = true
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.contentView = view
        apply()
    }

    private func apply() {
        if place == .hidden { panel.orderOut(nil) } else { panel.orderFrontRegardless() }
        // By the cursor the bird can't be caught, so clicks pass through it. Sitting still, a click opens Perch.
        panel.ignoresMouseEvents = place == .cursor
        hasSpot = false
    }

    /// Where the bird wants to be right now.
    private func target() -> NSPoint {
        let size = BirdView.size
        switch place {
        case .cursor, .hidden:
            let mouse = NSEvent.mouseLocation
            let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
            var point = NSPoint(x: mouse.x + 14, y: mouse.y - size.height - 10)
            if let frame = screen?.frame {
                if point.y < frame.minY { point.y = mouse.y + 18 }
                if point.x + size.width > frame.maxX { point.x = mouse.x - size.width - 14 }
            }
            return point
        case .top:
            guard let screen = NSScreen.main else { return .zero }
            return NSPoint(x: screen.frame.midX - CGFloat(13) * BirdView.unit, y: screen.visibleFrame.maxY - size.height)
        case .corner:
            return cornerSpot()
        case .window:
            // Perched on top of the chat window, toward its right side. With no room above, just inside its top.
            guard let chat = chatFrame, let main = NSScreen.screens.first else { return cornerSpot() }
            let top = main.frame.maxY - chat.minY
            var point = NSPoint(x: chat.maxX - size.width - 70, y: top - 6)
            let screen = NSScreen.screens.first { $0.frame.contains(NSPoint(x: chat.midX, y: top - 20)) } ?? main
            if point.y + size.height > screen.visibleFrame.maxY { point.y = top - size.height - 44 }
            if point.x < chat.minX { point.x = chat.minX + 8 }
            return point
        }
    }

    private func cornerSpot() -> NSPoint {
        guard let screen = NSScreen.main else { return .zero }
        return NSPoint(x: screen.visibleFrame.maxX - BirdView.size.width - 12, y: screen.visibleFrame.minY + 12)
    }

    /// Called many times a second: glide a little of the way toward where the bird wants to be.
    func glide() {
        guard place != .hidden else { return }
        let want = target()
        if !hasSpot { spot = want; hasSpot = true }
        spot.x += (want.x - spot.x) * 0.2
        spot.y += (want.y - spot.y) * 0.2
        panel.setFrameOrigin(NSPoint(x: spot.x.rounded(), y: spot.y.rounded()))
    }
}
