import AppKit

// The chicken on your screen: a small see-through window on top of everything, at the right edge.
// Most of the time it is just the bird on its branch, with two or three words on a sign while an agent works.
// A card hangs under the branch for three things only: an agent needs your OK, an agent finished,
// and what happened while you were away. Then the card goes and it is just the bird again.

enum Place: String {
    case pinned, hidden
}

/// A card under the branch.
struct Card {
    enum Kind { case needs, done, away }
    var kind: Kind
    /// The agent it is about ("" for the away card).
    var agentId: String
    /// A tiny bird beside the title, or none.
    var bird: String?
    var title: String
    var lines: [(bird: String?, text: String)]
    var button: String
    /// When it folds away by itself; nil means it stays until dealt with.
    var until: Date?
}

/// What the bird shows right now.
struct BirdShow {
    var kind = "chicken"
    var mood: Mood = .asleep
    /// The chat this bird stands for, always on the sign so you know which one it is.
    var name = ""
    /// What it is doing, in two or three words, under the name.
    var sign = ""
    var eggs = 0
    var helpers = 0
    var card: Card?
    /// Other chats beside it on the branch: the ones that need you first, then busy ones. At most three.
    var friends: [(id: String, kind: String, needs: Bool)] = []
}

final class BirdView: NSView {
    var show = BirdShow() { didSet { needsDisplay = true } }
    var tick = 0 { didSet { needsDisplay = true } }
    /// The bird was clicked.
    var onBird: (() -> Void)?
    /// One of the other chats on the branch was clicked.
    var onFriend: ((String) -> Void)?
    /// A card's button was clicked.
    var onCardButton: ((Card) -> Void)?
    /// You let go after dragging it up or down, with where its window now is.
    var onMoved: ((NSPoint) -> Void)?

    /// How big one square of the bird is drawn: 2 is small, 3 is normal.
    static var unit: CGFloat = 3
    static let cardWidth: CGFloat = 216
    static var birdHeight: CGFloat { CGFloat(sceneHeight) * unit }
    static var size: NSSize { NSSize(width: 236, height: birdHeight + 190) }

    private var buttonRect = NSRect.zero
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

    // It slides up and down the edge of the screen, never away from it.
    override func mouseDragged(with event: NSEvent) {
        guard let from = dragFrom else { return }
        let now = NSEvent.mouseLocation
        if abs(now.y - from.y) > 4 { didDrag = true }
        if didDrag { window?.setFrameOrigin(NSPoint(x: windowFrom.x, y: windowFrom.y + now.y - from.y)) }
    }

    override func mouseUp(with event: NSEvent) {
        defer { dragFrom = nil }
        if didDrag {
            if let origin = window?.frame.origin { onMoved?(origin) }
            return
        }
        let point = convert(event.locationInWindow, from: nil)
        if let card = show.card, buttonRect.contains(point) { onCardButton?(card); return }
        // The other chats sit 9 squares apart, after the helpers, from square 24 on.
        let unit = BirdView.unit
        let firstFriend = CGFloat(show.helpers > 0 ? 24 + min(show.helpers, 2) * 9 : 24)
        let cellX = point.x / unit
        if point.y > 14 * unit && point.y < 28 * unit && cellX >= firstFriend {
            let index = Int((cellX - firstFriend) / 9)
            if index < show.friends.count { onFriend?(show.friends[index].id); return }
        }
        if point.y < BirdView.birdHeight + 12 { onBird?() }
    }

    private let wood = hexColor("#8a5a34")
    private let woodDark = hexColor("#5c3b22")
    private let woodInk = hexColor("#fff3df")
    private let paper = hexColor("#fffdf5")
    private let paperInk = hexColor("#2a2010")
    private let amber = hexColor("#e8922a")
    private let green = hexColor("#2f8a5b")

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        let unit = BirdView.unit
        let birdHeight = BirdView.birdHeight
        buttonRect = .zero

        // The bird, its eggs and its helpers.
        ctx.setShouldAntialias(false)
        drawScene(ctx, unit: unit, kind: show.kind, mood: show.mood, tick: tick, eggs: show.eggs, helpers: show.helpers,
                  friends: show.friends.map { $0.kind }, needy: show.friends.filter { $0.needs }.count)

        // A ring round the bird for the two moments that matter: amber and blinking when an agent needs you, green when one is done.
        ctx.setShouldAntialias(true)
        if let card = show.card, card.kind != .away {
            let blinkOff = card.kind == .needs && tick % 6 >= 3
            if !blinkOff {
                let ring = NSBezierPath(roundedRect: NSRect(x: 3 * unit, y: 5 * unit, width: 20 * unit, height: 24 * unit), xRadius: 8, yRadius: 8)
                (card.kind == .needs ? amber : green).setStroke()
                ring.lineWidth = 3
                ring.stroke()
            }
        }

        // The branch, out from the edge of the screen.
        let branchTop = birdHeight - 2 * unit
        woodDark.setFill()
        NSBezierPath(roundedRect: NSRect(x: 0, y: branchTop, width: bounds.width + 8, height: 11), xRadius: 5, yRadius: 5).fill()
        wood.setFill()
        NSBezierPath(roundedRect: NSRect(x: 3, y: branchTop + 1, width: bounds.width + 8, height: 6), xRadius: 3, yRadius: 3).fill()

        let hangTop = branchTop + 11
        if let card = show.card {
            drawRopes(from: hangTop)
            drawCard(card, top: hangTop + 10)
        } else if !show.name.isEmpty || !show.sign.isEmpty {
            drawRopes(from: hangTop)
            drawSign(name: show.name, words: show.sign, top: hangTop + 10)
        }
    }

    private func drawRopes(from top: CGFloat) {
        woodDark.setFill()
        NSRect(x: 26, y: top, width: 2, height: 10).fill()
        NSRect(x: 74, y: top, width: 2, height: 10).fill()
    }

    /// The wooden sign: the chat's name on top, what it is doing under it.
    private func drawSign(name: String, words: String, top: CGFloat) {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        style.alignment = .center
        let nameAttributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12, weight: .heavy), .foregroundColor: woodInk, .paragraphStyle: style]
        let wordAttributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: woodInk.withAlphaComponent(0.9), .paragraphStyle: style]
        let widest = max((name as NSString).size(withAttributes: nameAttributes).width, (words as NSString).size(withAttributes: wordAttributes).width)
        let width = min(BirdView.cardWidth, max(96, ceil(widest) + 22))
        let twoLines = !name.isEmpty && !words.isEmpty
        let box = NSRect(x: 12, y: top, width: width, height: twoLines ? 38 : 24)
        woodDark.setFill()
        NSBezierPath(roundedRect: box.offsetBy(dx: 0, dy: 2), xRadius: 4, yRadius: 4).fill()
        wood.setFill()
        let plank = NSBezierPath(roundedRect: box, xRadius: 4, yRadius: 4)
        plank.fill()
        woodDark.setStroke()
        plank.lineWidth = 2
        plank.stroke()
        if twoLines {
            (name as NSString).draw(in: NSRect(x: box.minX + 8, y: box.minY + 4, width: box.width - 16, height: 16), withAttributes: nameAttributes)
            (words as NSString).draw(in: NSRect(x: box.minX + 8, y: box.minY + 20, width: box.width - 16, height: 15), withAttributes: wordAttributes)
        } else {
            ((name.isEmpty ? words : name) as NSString).draw(in: box.insetBy(dx: 8, dy: 4), withAttributes: name.isEmpty ? wordAttributes : nameAttributes)
        }
    }

    private func drawCard(_ card: Card, top: CGFloat) {
        let titleFont = NSFont.systemFont(ofSize: 12.5, weight: .bold)
        let lineFont = NSFont.systemFont(ofSize: 11.5, weight: .regular)
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        let ink: [NSAttributedString.Key: Any] = [.foregroundColor: paperInk, .paragraphStyle: style]
        let lines = card.lines.prefix(3)
        let height = 12 + 20 + CGFloat(lines.count) * 19 + 6 + 28 + (card.until == nil ? 10 : 16)
        let box = NSRect(x: 12, y: top, width: BirdView.cardWidth, height: height)
        let edge = card.kind == .needs ? amber : outlineColor

        edge.setFill()
        NSBezierPath(roundedRect: box.offsetBy(dx: 0, dy: 3), xRadius: 8, yRadius: 8).fill()
        paper.setFill()
        let sheet = NSBezierPath(roundedRect: box, xRadius: 8, yRadius: 8)
        sheet.fill()
        edge.setStroke()
        sheet.lineWidth = 2
        sheet.stroke()

        // Title, with the agent's own bird beside it.
        var x = box.minX + 10
        var y = box.minY + 10
        if let bird = card.bird {
            birdImage(kind: bird, height: 20).draw(in: NSRect(x: x, y: y - 1, width: 16, height: 20), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            x += 21
        }
        (card.title as NSString).draw(in: NSRect(x: x, y: y, width: box.maxX - 10 - x, height: 18), withAttributes: ink.merging([.font: titleFont]) { $1 })
        y += 22

        for line in lines {
            var lineX = box.minX + 10
            if let bird = line.bird {
                birdImage(kind: bird, height: 16).draw(in: NSRect(x: lineX, y: y, width: 13, height: 16), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                lineX += 18
            }
            (line.text as NSString).draw(in: NSRect(x: lineX, y: y, width: box.maxX - 10 - lineX, height: 16), withAttributes: ink.merging([.font: lineFont]) { $1 })
            y += 19
        }
        y += 4

        // The one button.
        let label = card.button as NSString
        let buttonFont = NSFont.systemFont(ofSize: 11.5, weight: .bold)
        let labelWidth = ceil(label.size(withAttributes: [.font: buttonFont]).width)
        buttonRect = NSRect(x: box.minX + 10, y: y, width: labelWidth + 22, height: 26)
        outlineColor.setFill()
        NSBezierPath(roundedRect: buttonRect, xRadius: 7, yRadius: 7).fill()
        label.draw(at: NSPoint(x: buttonRect.minX + 11, y: buttonRect.minY + 6), withAttributes: [.font: buttonFont, .foregroundColor: NSColor.white])

        // A card that folds away by itself shows how long it has left.
        if let until = card.until {
            let left = max(0, min(1, until.timeIntervalSinceNow / 4.5))
            outlineColor.setFill()
            NSBezierPath(roundedRect: NSRect(x: box.minX + 10, y: box.maxY - 9, width: (box.width - 20) * CGFloat(left), height: 3), xRadius: 1.5, yRadius: 1.5).fill()
        }
    }
}

final class Overlay {
    let panel: NSPanel
    let view = BirdView(frame: NSRect(origin: .zero, size: BirdView.size))
    var place: Place = .pinned { didSet { apply() } }
    /// How far down the right edge the window's bottom sits. Nil until you have dragged it: then it starts a third of the way down.
    var edgeY: CGFloat? { didSet { apply() } }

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

    /// Makes the bird small (2) or normal (3).
    func setUnit(_ unit: CGFloat) {
        BirdView.unit = unit
        panel.setContentSize(BirdView.size)
        view.frame = NSRect(origin: .zero, size: BirdView.size)
        view.needsDisplay = true
        apply()
    }

    private func apply() {
        if place == .hidden { panel.orderOut(nil) } else { panel.orderFrontRegardless() }
        guard let screen = NSScreen.main else { return }
        let size = BirdView.size
        let area = screen.visibleFrame
        let wanted = edgeY ?? (area.maxY - size.height - area.height * 0.22)
        let y = min(max(wanted, area.minY), area.maxY - size.height)
        panel.setFrameOrigin(NSPoint(x: area.maxX - size.width, y: y))
    }

    /// Puts the bird back on the edge of the screen (after it was dragged, or the screens changed).
    func settle() { apply() }
}
