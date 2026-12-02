import AppKit

// What Perch puts on your screen:
//   - the home on the screen's edge, with its perch, where chats that are working sit with a small bubble;
//   - the bird of the chat you're in, which comes down to you (by the chat box, following your cursor, flying while it
//     waits, or where you dropped it);
//   - any bird that needs you, which flies to the middle of the screen and waves until you tap it;
//   - eggs, flying from a bird into the home when it finishes a task.

/// One bird, as the stage shows it.
struct StageBird {
    var id: String
    var kind: String
    var mood: Mood
    /// A short name ("COO"), for bubbles that have room for it.
    var name: String
    /// What it is doing, in a few words.
    var line: String
    var helpers: Int = 0
    var needs = false
    /// It needs you, and here is what it is asking (a plain sentence), when known.
    var ask = ""
}

/// Where the bird of the chat you're in lives.
enum BirdMode: String, CaseIterable {
    case box, cursor, fly, drop
    var title: String {
        switch self { case .box: return "Chat box"; case .cursor: return "Cursor"; case .fly: return "Flies"; case .drop: return "Dropped" }
    }
}

// ---- Bubbles: drawn like the birds, in their own colors, with clean words ----

/// A bird's bubble colors: a light wash of its feathers and its strongest color for the outline and name.
func bubbleLook(_ kind: String) -> (bg: NSColor, ink: NSColor) {
    let fixed: [String: (String, String)] = ["chicken": ("#fde4df", "#b8342a"), "flamingo": ("#fde6ee", "#b84d76"), "duck": ("#fff0d4", "#b5650c"), "phoenix": ("#fff3c4", "#c2337a")]
    if let f = fixed[kind] { return (hexColor(f.0), hexColor(f.1)) }
    guard let s = species(kind) else { return (hexColor("#fffaf0"), outlineColor) }
    var counts: [Character: Int] = [:]
    for row in s.grid { for ch in row where !".kwsec".contains(ch) { counts[ch, default: 0] += 1 } }
    let main = counts.max { $0.value < $1.value }?.key
    let strong = main.flatMap { s.palette[$0] } ?? outlineColor
    return (toned(strong, 0.82), toned(strong, -0.25))
}

private let bubbleText = hexColor("#2a2433")

/// Draws a bubble whose tail points down at (x, bottom + tail). Short words fit on one line; longer ones wrap onto a
/// second line instead of being cut off. Returns its frame.
@discardableResult
func drawBubble(name: String?, line: String, kind: String, centerX: CGFloat, bottom: CGFloat, maxWidth: CGFloat, tail: CGFloat, in bounds: CGRect) -> CGRect {
    let look = bubbleLook(kind)
    let style = NSMutableParagraphStyle()
    style.lineBreakMode = .byWordWrapping
    style.lineSpacing = 0
    let font = NSFont.systemFont(ofSize: 11, weight: .semibold)
    let words = NSMutableAttributedString()
    if let name = name, !name.isEmpty { words.append(NSAttributedString(string: name + "  ", attributes: [.font: NSFont.systemFont(ofSize: 11, weight: .bold), .foregroundColor: look.ink])) }
    words.append(NSAttributedString(string: line, attributes: [.font: font, .foregroundColor: bubbleText]))
    words.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: words.length))
    let padX: CGFloat = 9, padY: CGFloat = 4
    let oneLine = ceil(words.size().width)
    let textWidth = min(maxWidth - padX * 2, oneLine + 1)
    // At most two lines: the words get the room they need, never a "…" in the middle of a word.
    let lineHeight = ceil(font.ascender - font.descender + font.leading) + 1
    let measured = ceil(words.boundingRect(with: NSSize(width: textWidth, height: 400), options: [.usesLineFragmentOrigin]).height)
    let textHeight = min(lineHeight * 2, max(lineHeight, measured))
    let width = (textWidth + padX * 2).rounded(.up)
    let height = (textHeight + padY * 2).rounded(.up)
    var x = (centerX - width / 2).rounded()
    x = max(bounds.minX + 2, min(x, bounds.maxX - width - 2))
    let frame = CGRect(x: x, y: bottom - height, width: width, height: height)
    notched(frame, look.ink)
    notched(frame.insetBy(dx: 2, dy: 2), look.bg)
    words.draw(with: CGRect(x: frame.minX + padX, y: frame.minY + padY, width: textWidth, height: textHeight + 1), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    // A two-step pixel tail.
    look.ink.setFill()
    NSRect(x: centerX - 3, y: frame.maxY, width: 6, height: 3).fill()
    NSRect(x: centerX - 1, y: frame.maxY + 3, width: 2, height: max(0, tail - 3)).fill()
    return frame
}

/// A rectangle with its corners cut by one point, like a pixel drawing.
private func notched(_ r: CGRect, _ color: NSColor) {
    color.setFill()
    NSRect(x: r.minX + 2, y: r.minY, width: r.width - 4, height: r.height).fill()
    NSRect(x: r.minX, y: r.minY + 2, width: r.width, height: r.height - 4).fill()
    NSRect(x: r.minX + 1, y: r.minY + 1, width: r.width - 2, height: r.height - 2).fill()
}

/// Draws a bird with its top-left at (x, y), `unit` points a cell, facing left when `flip`.
func drawBird(_ ctx: CGContext, kind: String, mood: Mood, tick: Int, x: CGFloat, y: CGFloat, unit: CGFloat, helpers: Int = 0, flip: Bool = false) {
    ctx.saveGState()
    ctx.setShouldAntialias(false)
    ctx.translateBy(x: x, y: y)
    if flip { ctx.translateBy(x: 16 * unit, y: 0); ctx.scaleBy(x: -1, y: 1) }
    ctx.translateBy(x: -5 * unit, y: -8 * unit)
    drawScene(ctx, unit: unit, kind: kind, mood: mood, tick: tick, eggs: 0, helpers: helpers)
    ctx.restoreGState()
}

// ---- The home, its perch, and the birds sitting on it ----

final class HomeView: NSView {
    var theme = homeThemes[0] { didSet { needsDisplay = true } }
    var perched: [StageBird] = [] { didSet { needsDisplay = true } }
    var extra = 0
    var state = HomeState()
    var perchLength: CGFloat = 170
    var tick = 0
    var onHouse: (() -> Void)?
    var onBird: ((String) -> Void)?
    var onLength: ((CGFloat) -> Void)?
    var onMoved: ((CGFloat) -> Void)?

    static let leftRoom: CGFloat = 120
    static let height: CGFloat = 176
    static func width(perch: CGFloat) -> CGFloat { leftRoom + perch + houseWidth }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var houseRect: CGRect { CGRect(x: bounds.width - houseWidth, y: bounds.height - houseHeight - 6, width: houseWidth, height: houseHeight) }
    private var perchY: CGFloat { houseRect.minY + perchDrop }
    private var tipX: CGFloat { houseRect.minX - perchLength }
    private var room: CGFloat { (perchLength - 14) / CGFloat(max(1, perched.count)) }
    private func birdRect(_ slot: Int) -> CGRect {
        let center = houseRect.minX - 4 - room * (CGFloat(slot) + 0.5)
        return CGRect(x: (center - 16).rounded(), y: perchY - 40 + 1, width: 32, height: 40)
    }
    /// Where a bird on the perch is, in this view, for an egg's flight.
    func birdCenter(_ id: String) -> CGPoint? {
        guard let i = perched.firstIndex(where: { $0.id == id }) else { return nil }
        let r = birdRect(i)
        return CGPoint(x: r.midX, y: r.midY)
    }
    var doorPoint: CGPoint { let d = houseDoor(theme); return CGPoint(x: houseRect.minX + d.x, y: houseRect.minY + d.y) }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        ctx.setShouldAntialias(false)
        drawPerch(ctx, x: tipX, y: perchY, length: perchLength, theme: theme)
        drawHouse(ctx, x: houseRect.minX, y: houseRect.minY, theme: theme, state: state)
        for (i, bird) in perched.enumerated() {
            let r = birdRect(i)
            drawBird(ctx, kind: bird.kind, mood: bird.mood, tick: tick + i * 3, x: r.minX, y: r.minY, unit: 2)
        }
        ctx.setShouldAntialias(true)
        // Bubbles: neighbours take turns low and high so each has room without covering another.
        for (i, bird) in perched.enumerated() {
            let r = birdRect(i)
            // Two-line bubbles are up to 34 points tall, so the high ones sit 38 points up and never touch the low ones.
            let lift: CGFloat = perched.count > 1 && i % 2 == 1 ? 38 : 0
            drawBubble(name: nil, line: bird.line, kind: bird.kind, centerX: r.midX, bottom: r.minY - 6 - lift, maxWidth: max(96, min(170, room * 2 - 12)), tail: 6 + lift, in: bounds)
        }
        if extra > 0 { chip("+\(extra)", at: CGPoint(x: tipX + 2, y: perchY - 22)) }
        // How many tasks got done today, under the house.
        let done = "\(state.eggs) done"
        let font = NSFont.systemFont(ofSize: 10.5, weight: .bold)
        let w = ceil((done as NSString).size(withAttributes: [.font: font]).width) + 14
        let badge = CGRect(x: houseRect.midX - w / 2, y: houseRect.maxY - 9, width: w, height: 16)
        hexColor("#2a2433").setFill()
        NSBezierPath(roundedRect: badge, xRadius: 8, yRadius: 8).fill()
        (done as NSString).draw(at: CGPoint(x: badge.minX + 7, y: badge.minY + 1.5), withAttributes: [.font: font, .foregroundColor: hexColor("#fff7e6")])
    }

    private func chip(_ text: String, at p: CGPoint) {
        let font = NSFont.systemFont(ofSize: 10, weight: .bold)
        let w = ceil((text as NSString).size(withAttributes: [.font: font]).width) + 10
        let r = CGRect(x: p.x, y: p.y, width: w, height: 15)
        hexColor("#2a2433").setFill()
        NSBezierPath(roundedRect: r, xRadius: 5, yRadius: 5).fill()
        (text as NSString).draw(at: CGPoint(x: r.minX + 5, y: r.minY + 1), withAttributes: [.font: font, .foregroundColor: hexColor("#fff7e6")])
    }

    // Drag the perch's tip to size it; drag the house up or down the edge; click the house or a bird.
    private enum Drag { case tip(startX: CGFloat, startLength: CGFloat), house(startY: CGFloat, startOrigin: CGFloat) }
    private var drag: Drag?
    private var moved = false

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        moved = false
        if CGRect(x: tipX - 8, y: perchY - 8, width: 20, height: 24).contains(p) {
            drag = .tip(startX: NSEvent.mouseLocation.x, startLength: perchLength)
        } else if houseRect.contains(p) {
            drag = .house(startY: NSEvent.mouseLocation.y, startOrigin: window?.frame.minY ?? 0)
        } else { drag = nil }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let d = drag else { return }
        let now = NSEvent.mouseLocation
        switch d {
        case let .tip(startX, startLength):
            moved = true
            onLength?(max(90, min(220, startLength + (startX - now.x))))
        case let .house(startY, startOrigin):
            if abs(now.y - startY) > 4 { moved = true }
            if moved { onMoved?(startOrigin + now.y - startY) }
        }
    }

    override func mouseUp(with event: NSEvent) {
        defer { drag = nil }
        if moved { return }
        let p = convert(event.locationInWindow, from: nil)
        if houseRect.contains(p) { onHouse?(); return }
        for i in perched.indices where birdRect(i).insetBy(dx: -4, dy: -4).contains(p) { onBird?(perched[i].id); return }
    }

    override func resetCursorRects() {
        addCursorRect(CGRect(x: tipX - 8, y: perchY - 8, width: 20, height: 24), cursor: .resizeLeftRight)
    }
}

// ---- A bird off the perch: the chat you're in, or one that needs you ----

final class FlyerView: NSView {
    var bird: StageBird { didSet { needsDisplay = true } }
    var unit: CGFloat = 3
    var tick = 0
    var flip = false
    var asking = false { didSet { needsDisplay = true } }
    var onTap: (() -> Void)?
    var onGo: (() -> Void)?
    var onDropped: ((CGPoint) -> Void)?

    static let size = NSSize(width: 280, height: 170)

    init(bird: StageBird) {
        self.bird = bird
        super.init(frame: NSRect(origin: .zero, size: FlyerView.size))
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// The bird's own box: its feet on the bottom middle of the view.
    var birdRect: CGRect { CGRect(x: (bounds.midX - 8 * unit).rounded(), y: bounds.height - 20 * unit - 2, width: 16 * unit, height: 20 * unit) }
    private var goRect = CGRect.zero

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        goRect = .zero
        let r = birdRect
        drawBird(ctx, kind: bird.kind, mood: bird.mood, tick: tick, x: r.minX, y: r.minY, unit: unit, helpers: bird.helpers, flip: flip)
        ctx.setShouldAntialias(true)
        if bird.needs && asking {
            drawAsk(above: r)
        } else {
            drawBubble(name: bird.name, line: bird.line, kind: bird.kind, centerX: r.midX, bottom: r.minY - 6, maxWidth: 230, tail: 6, in: bounds)
            if bird.needs && tick % 6 < 4 {
                let bang = NSAttributedString(string: "!", attributes: [.font: NSFont.systemFont(ofSize: 18, weight: .black), .foregroundColor: hexColor("#e8922a")])
                bang.draw(at: CGPoint(x: r.maxX - 2, y: r.minY - 4))
            }
        }
    }

    /// The bubble that opens when you tap a bird that needs you: what it is asking, and a way to its chat.
    private func drawAsk(above r: CGRect) {
        let look = bubbleLook(bird.kind)
        let width: CGFloat = 232
        let title = NSAttributedString(string: "\(bird.name) needs your OK", attributes: [.font: NSFont.systemFont(ofSize: 12, weight: .bold), .foregroundColor: look.ink])
        let asking = bird.ask.isEmpty ? "It's waiting for you in its chat." : bird.ask
        let body = NSAttributedString(string: asking, attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: bubbleText])
        let bodyHeight = min(46, ceil(body.boundingRect(with: NSSize(width: width - 20, height: 200), options: [.usesLineFragmentOrigin]).height))
        let height = 10 + 16 + 4 + bodyHeight + 8 + 26 + 10
        let box = CGRect(x: (r.midX - width / 2).rounded(), y: r.minY - 8 - height, width: width, height: height).offsetBy(dx: 0, dy: 0)
        let frame = CGRect(x: max(2, min(box.minX, bounds.width - width - 2)), y: max(2, box.minY), width: width, height: height)
        notched(frame, look.ink)
        notched(frame.insetBy(dx: 2, dy: 2), look.bg)
        title.draw(at: CGPoint(x: frame.minX + 10, y: frame.minY + 9))
        body.draw(with: CGRect(x: frame.minX + 10, y: frame.minY + 29, width: width - 20, height: bodyHeight), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        let label = NSAttributedString(string: "Take me there", attributes: [.font: NSFont.systemFont(ofSize: 12, weight: .bold), .foregroundColor: NSColor.white])
        goRect = CGRect(x: frame.minX + 10, y: frame.maxY - 36, width: ceil(label.size().width) + 22, height: 26)
        look.ink.setFill()
        NSBezierPath(roundedRect: goRect, xRadius: 5, yRadius: 5).fill()
        label.draw(at: CGPoint(x: goRect.minX + 11, y: goRect.minY + 5))
        look.ink.setFill()
        NSRect(x: r.midX - 3, y: frame.maxY, width: 6, height: 3).fill()
        NSRect(x: r.midX - 1, y: frame.maxY + 3, width: 2, height: 5).fill()
    }

    private var dragFrom: CGPoint?
    private var windowFrom = CGPoint.zero
    private var dragged = false

    override func mouseDown(with event: NSEvent) {
        dragFrom = NSEvent.mouseLocation
        windowFrom = window?.frame.origin ?? .zero
        dragged = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let from = dragFrom else { return }
        let now = NSEvent.mouseLocation
        if hypot(now.x - from.x, now.y - from.y) > 5 { dragged = true }
        if dragged { window?.setFrameOrigin(CGPoint(x: windowFrom.x + now.x - from.x, y: windowFrom.y + now.y - from.y)) }
    }

    override func mouseUp(with event: NSEvent) {
        defer { dragFrom = nil }
        if dragged, let frame = window?.frame { onDropped?(CGPoint(x: frame.midX, y: frame.minY + 2)); return }
        let p = convert(event.locationInWindow, from: nil)
        if goRect.contains(p) { onGo?(); return }
        if birdRect.insetBy(dx: -6, dy: -6).contains(p) || asking { onTap?() }
    }
}

/// A see-through window that stays on top of everything, on every desktop, without taking focus.
private func overlayPanel(size: NSSize) -> NSPanel {
    let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.level = .statusBar
    panel.isFloatingPanel = true
    panel.hidesOnDeactivate = false
    panel.isReleasedWhenClosed = false
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    return panel
}

// ---- The stage: puts it all on screen and moves it ----

final class Stage {
    private let homePanel: NSPanel
    let home = HomeView(frame: .zero)
    private var flyers: [String: (panel: NSPanel, view: FlyerView, at: CGPoint)] = [:]
    private var eggs: [(panel: NSPanel, from: CGPoint, to: CGPoint, start: Date)] = []
    private var animTick = 0
    private var frameCount = 0

    var hidden = false { didSet { apply() } }
    var mode: BirdMode = .box
    var dropPoint: CGPoint?
    var unit: CGFloat = 3 { didSet { for f in flyers.values { f.view.unit = unit; f.view.needsDisplay = true } } }
    /// How far down the screen's right edge the home sits (its window's bottom), once you have moved it.
    var edgeY: CGFloat? { didSet { apply() } }
    /// The front AI app's window, in screen points, so the bird can sit by its chat box.
    var chatWindow: CGRect?
    var onHouse: (() -> Void)?
    var onOpen: ((String) -> Void)?
    var onDropped: ((CGPoint) -> Void)?
    var onEdgeMoved: ((CGFloat) -> Void)?
    var onLength: ((CGFloat) -> Void)?

    private var you: StageBird?
    private var needy: [StageBird] = []
    private var asking = Set<String>()

    init() {
        homePanel = overlayPanel(size: NSSize(width: HomeView.width(perch: 170), height: HomeView.height))
        homePanel.contentView = home
        home.onHouse = { [weak self] in self?.onHouse?() }
        home.onBird = { [weak self] id in self?.onOpen?(id) }
        home.onLength = { [weak self] length in
            guard let self = self else { return }
            self.home.perchLength = length
            self.onLength?(length)
            self.apply()
        }
        home.onMoved = { [weak self] y in self?.edgeY = y; self?.onEdgeMoved?(y) }
        apply()
    }

    /// Lays the home out on the right edge of the main screen.
    func apply() {
        if hidden {
            homePanel.orderOut(nil)
            for f in flyers.values { f.panel.orderOut(nil) }
            return
        }
        guard let screen = NSScreen.main else { return }
        let area = screen.visibleFrame
        let size = NSSize(width: HomeView.width(perch: home.perchLength), height: HomeView.height)
        let wanted = edgeY ?? (area.maxY - size.height - area.height * 0.2)
        let y = min(max(wanted, area.minY), area.maxY - size.height)
        homePanel.setFrame(NSRect(x: area.maxX - size.width, y: y, width: size.width, height: size.height), display: true)
        home.frame = NSRect(origin: .zero, size: size)
        home.window?.invalidateCursorRects(for: home)
        homePanel.orderFrontRegardless()
        for f in flyers.values { f.panel.orderFrontRegardless() }
    }

    /// Hands the stage what to show now.
    func show(perched: [StageBird], extra: Int, you: StageBird?, needy: [StageBird], state: HomeState) {
        home.perched = perched
        home.extra = extra
        home.state = state
        self.you = you
        self.needy = needy
        var wanted = Set(needy.map { $0.id })
        if let you = you { wanted.insert(you.id) }
        for (id, f) in flyers where !wanted.contains(id) { f.panel.orderOut(nil); flyers[id] = nil; asking.remove(id) }
        for bird in needy + (you.map { [$0] } ?? []) {
            if let f = flyers[bird.id] { f.view.bird = bird; f.view.asking = asking.contains(bird.id) && bird.needs }
            else { makeFlyer(bird) }
            // A bird that follows your cursor lets every click through, so it never gets in your way.
            flyers[bird.id]?.panel.ignoresMouseEvents = mode == .cursor && !bird.needs
        }
    }

    private func makeFlyer(_ bird: StageBird) {
        let view = FlyerView(bird: bird)
        view.unit = unit
        let panel = overlayPanel(size: FlyerView.size)
        panel.contentView = view
        let id = bird.id
        view.onTap = { [weak self] in
            guard let self = self, let f = self.flyers[id] else { return }
            if f.view.bird.needs {
                if self.asking.contains(id) { self.asking.remove(id) } else { self.asking.insert(id) }
                f.view.asking = self.asking.contains(id)
            }
        }
        view.onGo = { [weak self] in self?.asking.remove(id); self?.onOpen?(id) }
        view.onDropped = { [weak self] point in
            guard let self = self else { return }
            self.dropPoint = point
            self.mode = .drop
            self.flyers[id]?.at = point
            self.onDropped?(point)
        }
        // A new bird starts at the home's door, so it comes from the house.
        let start = homeDoorOnScreen()
        flyers[bird.id] = (panel, view, start)
        place(id)
        if !hidden { panel.orderFrontRegardless() }
    }

    /// The home's door, on the screen.
    func homeDoorOnScreen() -> CGPoint {
        let d = home.doorPoint
        return CGPoint(x: homePanel.frame.minX + d.x, y: homePanel.frame.maxY - d.y)
    }

    /// Where a bird is on the screen right now (for an egg's flight).
    func birdOnScreen(_ id: String) -> CGPoint? {
        if let f = flyers[id] { return CGPoint(x: f.at.x, y: f.at.y + 30) }
        if let c = home.birdCenter(id) { return CGPoint(x: homePanel.frame.minX + c.x, y: homePanel.frame.maxY - c.y) }
        return nil
    }

    /// An egg flies from a bird into the home.
    func layEgg(from id: String) {
        guard !hidden, let from = birdOnScreen(id) else { return }
        let panel = overlayPanel(size: NSSize(width: 12, height: 13))
        let view = EggView(frame: NSRect(x: 0, y: 0, width: 12, height: 13))
        panel.contentView = view
        panel.setFrameOrigin(CGPoint(x: from.x - 6, y: from.y - 6))
        panel.orderFrontRegardless()
        eggs.append((panel, from, homeDoorOnScreen(), Date()))
    }

    /// Where the bird of the chat you're in wants to be (its feet), by your chosen mode.
    private func youTarget(_ bird: StageBird, t: Double) -> CGPoint {
        let area = NSScreen.main?.visibleFrame ?? .zero
        let busy = bird.mood == .working || bird.mood == .thinking || bird.mood == .onIt || bird.mood == .peck || bird.mood == .hum
        switch mode {
        case .cursor:
            let m = NSEvent.mouseLocation
            return CGPoint(x: m.x + 34, y: m.y - 66)
        case .fly where busy:
            return CGPoint(x: area.midX + CGFloat(sin(t / 1.4)) * area.width * 0.25, y: area.midY + CGFloat(sin(t / 0.7)) * area.height * 0.15)
        case .drop:
            if let p = dropPoint { return p }
            fallthrough
        default:
            if let w = chatWindow {
                return CGPoint(x: w.maxX - 90 + (busy ? CGFloat(sin(t / 1.6)) * 40 : 0), y: w.minY + 74)
            }
            return CGPoint(x: area.maxX - 260, y: area.minY + 80)
        }
    }

    private func place(_ id: String) {
        guard let f = flyers[id] else { return }
        f.panel.setFrameOrigin(CGPoint(x: (f.at.x - FlyerView.size.width / 2).rounded(), y: (f.at.y - 2).rounded()))
    }

    /// Called about thirty times a second: moves the birds and eggs; every few frames, the next animation frame.
    func step() {
        frameCount += 1
        let t = Date().timeIntervalSinceReferenceDate
        let area = NSScreen.main?.visibleFrame ?? .zero
        if frameCount % 5 == 0 {
            animTick += 1
            home.tick = animTick
            home.state.t = t * 1000
            home.needsDisplay = true
        }
        for (i, bird) in needy.enumerated() {
            guard var f = flyers[bird.id] else { continue }
            let target = asking.contains(bird.id)
                ? CGPoint(x: area.midX + CGFloat(i) * 110, y: area.maxY - area.height * 0.42)
                : CGPoint(x: area.midX + CGFloat(i) * 110 + CGFloat(sin(t * 4 + Double(i))) * 6, y: area.maxY - area.height * 0.42 + CGFloat(sin(t * 5.5 + Double(i))) * 4)
            move(&f, toward: target, id: bird.id)
        }
        if let bird = you, var f = flyers[bird.id], !bird.needs {
            move(&f, toward: youTarget(bird, t: t), id: bird.id, gentle: mode == .fly)
        }
        // Eggs: a short arc into the home's door.
        let now = Date()
        eggs = eggs.filter { egg in
            let p = min(1, now.timeIntervalSince(egg.start) / 0.9)
            if p >= 1 { egg.panel.orderOut(nil); return false }
            let e = CGFloat(p < 0.5 ? 2 * p * p : 1 - pow(-2 * p + 2, 2) / 2)
            let x = egg.from.x + (egg.to.x - egg.from.x) * e
            let y = egg.from.y + (egg.to.y - egg.from.y) * e + CGFloat(sin(Double(e) * .pi)) * 60
            egg.panel.setFrameOrigin(CGPoint(x: x - 6, y: y - 6))
            return true
        }
    }

    private func move(_ f: inout (panel: NSPanel, view: FlyerView, at: CGPoint), toward target: CGPoint, id: String, gentle: Bool = false) {
        let k: CGFloat = gentle ? 0.06 : 0.14
        let dx = target.x - f.at.x, dy = target.y - f.at.y
        f.at = CGPoint(x: f.at.x + dx * k, y: f.at.y + dy * k)
        if abs(dx) > 3 { f.view.flip = dx < 0 }
        if frameCount % 5 == 0 { f.view.tick = animTick; f.view.needsDisplay = true }
        flyers[id] = f
        place(id)
    }
}

/// An egg in flight.
private final class EggView: NSView {
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setShouldAntialias(false)
        drawEgg(Painter(ctx: ctx, unit: 2), x: 0.5, y: 0.5)
    }
}
