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
    /// The bird of the chat you're in: it shows its name, so you can tell which one is yours.
    var isYou = false
}

/// Where the bird of the chat you're in lives.
enum BirdMode: String, CaseIterable {
    /// By the chat box; following the cursor; on the perch taking a lap now and then; where you dropped it; or staying
    /// home on the perch with everyone else.
    case box, cursor, fly, drop, home
    var title: String {
        switch self { case .box: return "Chat box"; case .cursor: return "Cursor"; case .fly: return "Takes laps"; case .drop: return "Dropped"; case .home: return "Stays home" }
    }
}

// ---- Bubbles: drawn like the birds, in their own colors, with clean words ----

/// A bird's bubble colors: a light wash of its feathers and its strongest color for the outline and name.
func bubbleLook(_ kind: String) -> (bg: NSColor, ink: NSColor) {
    let fixed: [String: (String, String)] = ["chicken": ("#fde4df", "#b8342a"), "flamingo": ("#fde6ee", "#b84d76"), "duck": ("#fff0d4", "#b5650c"), "phoenix": ("#efe8fb", "#5b41ad")]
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
func drawBird(_ ctx: CGContext, kind: String, mood: Mood, tick: Int, x: CGFloat, y: CGFloat, unit: CGFloat, helpers: Int = 0, flip: Bool = false, signs: Bool = true) {
    ctx.saveGState()
    ctx.setShouldAntialias(false)
    ctx.translateBy(x: x, y: y)
    if flip { ctx.translateBy(x: 16 * unit, y: 0); ctx.scaleBy(x: -1, y: 1) }
    ctx.translateBy(x: -5 * unit, y: -8 * unit)
    drawScene(ctx, unit: unit, kind: kind, mood: mood, tick: tick, eggs: 0, helpers: helpers, signs: signs)
    ctx.restoreGState()
}

// ---- The home, its perch, its nest, and the birds sitting on it ----

/// Which edge of the screen the home holds on to. On the left everything is mirrored: the house on the left, the
/// perch reaching right.
enum Side: String { case right, left }

final class HomeView: NSView {
    var theme = homeThemes[0] { didSet { needsDisplay = true } }
    var perched: [StageBird] = [] { didSet { needsDisplay = true } }
    var extra = 0
    var state = HomeState()
    var perchLength: CGFloat = 240
    var side: Side = .right { didSet { needsDisplay = true } }
    var tick = 0
    /// Birds away on a trip to the nest (not drawn on the perch meanwhile).
    var away = Set<String>()
    /// Eggs still on their way to the nest (the nest shows them when they land).
    var eggsInFlight = 0
    /// Of those, the ones a bird is carrying to the nest: the "done" count goes up as each one lands.
    var eggsLanding = 0
    var onHouse: (() -> Void)?
    var onNest: (() -> Void)?
    var onBird: ((String) -> Void)?
    var onLength: ((CGFloat) -> Void)?
    var onMoved: ((CGFloat) -> Void)?
    /// You let go of the house after dragging it; where (on the screen), so the home can change sides.
    var onDropped: ((CGPoint) -> Void)?
    /// Bird Choir: a bird chirps (you double-clicked it, or it landed on a stack).
    var onChirp: ((String) -> Void)?
    /// Egg Toss: you're pulling an egg from the nest to this point on the screen; and you let go.
    var onTossAim: ((CGPoint) -> Void)?
    var onTossRelease: (() -> Void)?
    /// Bird Stack: how tall a stack just got.
    var onStacked: ((Int) -> Void)?

    // Play on the perch.
    private var hopUntil: [String: Date] = [:]
    /// Bird Stack: birds sitting on another bird's head, by the bird at the bottom (bottom first).
    private var stacks: [String: [String]] = [:]
    private var stackSince: [String: Date] = [:]
    private var falling: [(id: String, kind: String, from: CGPoint, start: Date, dir: CGFloat)] = []
    private var carrying: (id: String, kind: String, at: CGPoint)?
    private var pendingOpen: DispatchWorkItem?
    /// The last click on a bird (which bird, when), to tell a double-click ourselves.
    private var lastClick: (id: String, at: Date)?
    /// A little note over a bird that just chirped.
    private var noteUntil: [String: Date] = [:]
    private var onTop: Set<String> { Set(stacks.values.flatMap { $0 }) }
    private func kindOf(_ id: String) -> String { perched.first { $0.id == id }?.kind ?? "chicken" }

    static let sideRoom: CGFloat = 120
    /// Room for stacks and notes above the perch, the home, the nest and the signboard under it.
    static let height: CGFloat = 300
    /// Where the birds stand, from the top: the same for every home (each home sits so its perch meets this line).
    static let perchLine: CGFloat = 132
    static func width(perch: CGFloat) -> CGFloat { sideRoom + perch + houseWidth }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var left: Bool { side == .left }
    var houseRect: CGRect { CGRect(x: left ? 0 : bounds.width - houseWidth, y: HomeView.perchLine - perchDrop(theme), width: houseWidth, height: houseHeight) }
    private var perchY: CGFloat { HomeView.perchLine }
    /// Where the perch meets the home, and how far it reaches out from there to its tip.
    private var perchRoot: CGFloat { left ? houseRect.maxX - theme.perchAt.x * 2 : houseRect.minX + theme.perchAt.x * 2 }
    private var perchReach: CGFloat { shownLength + theme.perchAt.x * 2 }
    /// The signboard as last drawn, and whose words it shows (a click on it opens that chat).
    private var signRect: CGRect?
    /// The bottom of the sign while it hangs down (the nest list opens under it), else nil.
    var signBottom: CGFloat? { signRect?.maxY }
    private var signBird: String?
    /// How far the sign is rolled down (0 rolled up, 1 all the way down).
    private var roll: CGFloat = 0
    private var rollWanted: CGFloat = 0
    /// The bird under your pointer, and when its sign rolls back up after you move away.
    private var hoverId: String?
    private var hoverUntil = Date.distantPast
    /// The first bird that needs you, and what it's asking: the sign rolls down for it until you answer.
    var needsNote: (who: String, kind: String, words: String, id: String)?
    /// Something the whole flock wants you to know for a moment (your usage limit), shown on the sign.
    var notice: (who: String, kind: String, words: String, until: Date)?
    /// How much of your usage limit is used, once it's 80% or more: a small battery shows on the labels.
    var battery: Double?
    /// The sign is rolling: draw every frame until it settles.
    var animating: Bool { abs(rollWanted - roll) > 0.001 }
    /// The perch's free end.
    /// The perch as drawn: your length while anyone sits on it; with nobody at all it slides back to a short stub.
    private var shownLength: CGFloat = 240
    private var tipX: CGFloat { left ? houseRect.maxX + shownLength : houseRect.minX - shownLength }
    /// The bird of the chat you're in has your attention: it sits first, next to the house, half again as big, and
    /// takes half again the room.
    private func weight(_ slot: Int) -> CGFloat { perched.indices.contains(slot) && perched[slot].isYou ? 1.5 : 1 }
    private var room: CGFloat { (perchLength - 14) / max(1, perched.indices.reduce(CGFloat(0)) { $0 + weight($1) }) }
    private func birdRect(_ slot: Int) -> CGRect {
        let before = (0..<max(0, slot)).reduce(CGFloat(0)) { $0 + weight($1) }
        let offset = 4 + room * (before + weight(slot) / 2)
        let center = left ? houseRect.maxX + offset : houseRect.minX - offset
        let unit = birdUnit(slot)
        return CGRect(x: (center - 8 * unit).rounded(), y: perchY - 20 * unit + 1, width: 16 * unit, height: 20 * unit)
    }
    /// Pixels per dot: 3 for the bird of the chat you're in (still crisp), 2 for everyone else.
    private func birdUnit(_ slot: Int) -> CGFloat { weight(slot) > 1 ? 3 : 2 }
    /// Where a bird on the perch is, in this view.
    func birdCenter(_ id: String) -> CGPoint? {
        guard let i = perched.firstIndex(where: { $0.id == id }) else { return nil }
        let r = birdRect(i)
        return CGPoint(x: r.midX, y: r.midY)
    }
    /// Where a bird stands on the perch (its feet), in this view.
    func birdFeet(_ id: String) -> CGPoint? {
        guard let i = perched.firstIndex(where: { $0.id == id }) else { return nil }
        let r = birdRect(i)
        return CGPoint(x: r.midX, y: r.maxY)
    }
    var doorPoint: CGPoint { let d = houseDoor(theme); return CGPoint(x: houseRect.minX + d.x, y: houseRect.minY + d.y) }

    /// The nest hangs on a short rope under the house.
    var nestRect: CGRect { CGRect(x: (houseRect.midX - 21).rounded(), y: houseRect.maxY + 12, width: 42, height: 14) }
    /// Just above the nest: where a bird hovers to lay its egg.
    var nestTop: CGPoint { CGPoint(x: nestRect.midX, y: nestRect.minY - 2) }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        ctx.setShouldAntialias(false)
        let wanted: CGFloat = perched.isEmpty ? 34 : perchLength
        shownLength += (wanted - shownLength) * 0.35
        if abs(wanted - shownLength) < 1 { shownLength = wanted }
        // What sticks out of this home (a log, a walkway, a branch...), drawn from the home out to its tip; mirrored
        // when the home is on the left edge.
        ctx.saveGState()
        ctx.setShouldAntialias(true)
        ctx.translateBy(x: perchRoot, y: perchY)
        ctx.scaleBy(x: (left ? -1 : 1) * homeArtScale, y: homeArtScale)
        drawPerchBeam(ctx, theme: theme, x0: -perchReach / homeArtScale, x1: 0, y: 0, state: state)
        ctx.restoreGState()
        ctx.setShouldAntialias(false)
        drawNest(ctx)
        drawHouse(ctx, x: houseRect.minX, y: houseRect.minY, theme: theme, state: state)
        let now = Date()
        let t = now.timeIntervalSinceReferenceDate
        let hidden = onTop.union(falling.map { $0.id }).union(carrying.map { [$0.id] } ?? [])
        for (base, since) in stackSince where now.timeIntervalSince(since) > 8 { topple(base) }
        for (i, bird) in perched.enumerated() where !away.contains(bird.id) && !hidden.contains(bird.id) {
            let r = birdRect(i)
            let mood: Mood = (hopUntil[bird.id] ?? .distantPast) > now ? .done : bird.mood
            drawBird(ctx, kind: bird.kind, mood: mood, tick: tick + i * 3, x: r.minX, y: r.minY, unit: birdUnit(i), flip: left, signs: !holdsLabel(i, hidden: hidden))
            // Bird Choir: a little note floats up from a bird that just chirped.
            if let until = noteUntil[bird.id], until > now {
                let k = CGFloat(1 - until.timeIntervalSince(now) / 0.9)
                ctx.setShouldAntialias(true)
                NSAttributedString(string: "♪", attributes: [.font: NSFont.systemFont(ofSize: 16, weight: .bold), .foregroundColor: bubbleLook(bird.kind).ink.withAlphaComponent(1 - k)])
                    .draw(at: CGPoint(x: r.maxX - 4 + k * 6, y: r.minY - 10 - k * 18))
                ctx.setShouldAntialias(false)
            }
            // Bird Stack: whoever sits on its head, swaying more the higher it goes.
            for (k, top) in (stacks[bird.id] ?? []).enumerated() {
                let sway = CGFloat(sin(t * 4 + Double(k))) * CGFloat(k + 1) * 1.6
                drawBird(ctx, kind: kindOf(top), mood: .idle, tick: tick, x: r.minX + sway, y: r.minY - 30 * CGFloat(k + 1), unit: 2, flip: left)
            }
            // Its helpers sit beside it on the perch, on the side away from the house: as many as fit, then "+N".
            if bird.helpers > 0 {
                let fit = max(0, min(4, Int((room * weight(i) - r.width - 2) / 17)))
                let drawn = min(bird.helpers, fit)
                for k in 0..<drawn {
                    let cx = left ? r.maxX + 1 + CGFloat(k) * 17 : r.minX - 17 - CGFloat(k) * 17
                    drawChick(ctx, kind: bird.kind, x: cx, y: perchY - 19, unit: 2, hop: (tick / 2 + k) % 4 == 1, flip: left)
                }
                if bird.helpers > drawn {
                    ctx.setShouldAntialias(true)
                    let x = left ? r.maxX + 2 + CGFloat(drawn) * 17 : r.minX - 22 - CGFloat(drawn) * 17
                    chip("+\(bird.helpers - drawn)", at: CGPoint(x: x, y: perchY - 16))
                    ctx.setShouldAntialias(false)
                }
            }
        }
        // A toppled stack: the birds tumble off, then pop back to their own spots.
        falling.removeAll { now.timeIntervalSince($0.start) > 0.9 }
        for f in falling {
            let p = CGFloat(now.timeIntervalSince(f.start) / 0.9)
            ctx.saveGState()
            ctx.translateBy(x: f.from.x + f.dir * 46 * p + 16, y: f.from.y - 30 * p + 70 * p * p + 20)
            ctx.rotate(by: f.dir * p * 2.4)
            drawBird(ctx, kind: f.kind, mood: .onIt, tick: tick, x: -16, y: -20, unit: 2)
            ctx.restoreGState()
        }
        // The bird you're carrying to a stack.
        if let c = carrying { drawBird(ctx, kind: c.kind, mood: .onIt, tick: tick, x: c.at.x - 16, y: c.at.y - 26, unit: 2, flip: left) }
        ctx.setShouldAntialias(true)
        // The signboard under the perch: one bird at a time says what it's doing, in big words (a bird that needs you
        // first, then yours, then everyone else in turn). A small marker over its head shows who is talking.
        drawLabels(ctx, hidden: hidden)
        drawSignboard(ctx, hidden: hidden)
        if extra > 0 { chip("+\(extra)", at: CGPoint(x: left ? tipX - 22 : tipX + 2, y: perchY - 22)) }
        // How many tasks got done today, under the nest.
        let done = "\(max(0, state.eggs - eggsLanding)) done"
        let font = NSFont.systemFont(ofSize: 10.5, weight: .bold)
        let w = ceil((done as NSString).size(withAttributes: [.font: font]).width) + 14
        let badge = CGRect(x: nestRect.midX - w / 2, y: nestRect.maxY + 3, width: w, height: 16)
        hexColor("#2a2433").setFill()
        NSBezierPath(roundedRect: badge, xRadius: 8, yRadius: 8).fill()
        (done as NSString).draw(at: CGPoint(x: badge.minX + 7, y: badge.minY + 1.5), withAttributes: [.font: font, .foregroundColor: hexColor("#fff7e6")])
    }

    /// Whether a bird on the perch holds up a label now: the one you're pointing at, your open chat's, or one that
    /// needs you. Its signs (a thought, a Z) are left out meanwhile, since the label says it in words.
    private func holdsLabel(_ i: Int, hidden: Set<String>) -> Bool {
        guard perched.indices.contains(i) else { return false }
        let bird = perched[i]
        guard !bird.line.isEmpty, !away.contains(bird.id), !hidden.contains(bird.id), (stacks[bird.id] ?? []).isEmpty else { return false }
        return (bird.id == hoverId && hoverUntil > Date()) || bird.isYou || bird.needs
    }

    /// A bird holds up a label (its name and a few words) when you point at it; your open chat's bird always does.
    /// A label sits as low as it can without touching another, high enough that the bird can hop under it; its stick
    /// follows the bird's head as it hops and bobs.
    private func drawLabels(_ ctx: CGContext, hidden: Set<String>) {
        let look = labelLook(theme)
        var ends: [CGFloat] = [-.infinity, -.infinity]
        let order = perched.indices.sorted { birdRect($0).midX < birdRect($1).midX }
        ctx.saveGState()
        ctx.setShouldAntialias(true)
        for i in order {
            let bird = perched[i]
            guard holdsLabel(i, hidden: hidden) else { continue }
            let flag: LabelFlag = bird.needs ? .needs : bird.mood == .knockedOut ? .out : bird.mood == .done ? .done : .none
            let text: String
            switch flag {
            case .needs: text = "Needs you"
            case .done: text = "Done ✓"
            case .out: text = bird.line.contains("back ") ? "Back at " + (bird.line.components(separatedBy: "back ").last ?? "") : "Out of juice"
            case .none:
                let first = bird.line.components(separatedBy: " · ").first ?? bird.line
                text = first.count > 24 ? String(first.prefix(23)) + "…" : first
            }
            let name = bird.isYou ? "You · \(bird.name)" : bird.name
            let charge = flag == .none || flag == .out ? battery : nil
            let w = labelWidth(name: name, text: text, look: look, battery: charge != nil)
            let r = birdRect(i)
            let lo = r.midX - w / 2, hi = r.midX + w / 2
            // Left to right: the lowest height where it doesn't touch the label before it.
            let level = ends.firstIndex { lo > $0 + 6 } ?? 1
            ends[level] = hi
            let unit = birdUnit(i)
            let shown: Mood = (hopUntil[bird.id] ?? .distantPast) > Date() ? .done : bird.mood
            let motion = birdMotion(shown, tick: tick + i * 3)
            let head = r.minY + 6 + CGFloat(motion.y + motion.bob) * unit
            drawLabel(ctx, x: r.midX, bottom: r.minY - 2 * unit - 2 - CGFloat(level) * (labelHeight + 5), head: head, name: name, text: text, look: look, flag: flag, battery: charge)
        }
        ctx.restoreGState()
    }

    /// What the sign shows now: a bird that needs you (what it's asking), or a word about your usage limit. Nothing
    /// otherwise: it stays rolled up.
    private func signContent(_ hidden: Set<String>) -> (slot: Int?, who: String, kind: String, words: String, id: String?)? {
        if let n = needsNote { return (perched.firstIndex { $0.id == n.id }, n.who, n.kind, n.words, n.id) }
        if let n = notice, n.until > Date() { return (nil, n.who, n.kind, n.words, nil) }
        return nil
    }

    private func drawSignboard(_ ctx: CGContext, hidden: Set<String>) {
        signRect = nil; signBird = nil
        let width = min(330, shownLength - 24)
        guard width >= 100 else { roll = 0; rollWanted = 0; return }
        let content = signContent(hidden)
        rollWanted = content == nil ? 0 : 1
        roll += (rollWanted - roll) * 0.22
        if abs(rollWanted - roll) < 0.01 { roll = rollWanted }
        let middle = left ? perchRoot + perchReach / 2 : perchRoot - perchReach / 2
        ctx.saveGState()
        ctx.setShouldAntialias(true)
        let rope = theme.rope.map { hexColor($0) } ?? hexColor("#9fe3f7").withAlphaComponent(0.5)
        if roll < 0.02 || content == nil && roll < 0.02 {
            // Rolled up: a little roller under the perch.
            let rw: CGFloat = 54, rx = (middle - rw / 2).rounded(), ry = perchY + 16
            ctx.setFillColor(rope.cgColor)
            ctx.fill(CGRect(x: rx + 6, y: perchY + 4, width: 1.5, height: ry - perchY - 4))
            ctx.fill(CGRect(x: rx + rw - 7.5, y: perchY + 4, width: 1.5, height: ry - perchY - 4))
            drawRoller(ctx, x: rx, y: ry, w: rw, theme: theme, tab: true)
            ctx.restoreGState()
            return
        }
        let shown = content ?? lastContent
        guard let c = shown else { ctx.restoreGState(); return }
        lastContent = c
        let k = homeArtScale, pad = signPad(theme)
        let unitsW = width / k
        let lines = signLines(c.words, theme: theme, width: unitsW - pad * 2)
        let unitsH = signHeight(lines: lines.count)
        let rect = CGRect(x: (middle - width / 2).rounded(), y: perchY + 16, width: width, height: unitsH * k)
        ctx.setFillColor(rope.cgColor)
        ctx.fill(CGRect(x: rect.minX + 14, y: perchY + 4, width: 2, height: rect.minY - perchY - 4))
        ctx.fill(CGRect(x: rect.maxX - 16, y: perchY + 4, width: 2, height: rect.minY - perchY - 4))
        let visible = rect.height * roll
        ctx.saveGState()
        ctx.clip(to: CGRect(x: rect.minX - 20, y: rect.minY - 20, width: rect.width + 40, height: visible + 20))
        ctx.translateBy(x: rect.minX, y: rect.minY)
        ctx.scaleBy(x: k, y: k)
        drawSign(ctx, theme: theme, x: 0, y: 0, w: unitsW, h: unitsH, who: c.who, lines: lines, tint: bubbleLook(c.kind).ink, t: Date().timeIntervalSinceReferenceDate * 1000)
        ctx.restoreGState()
        drawRoller(ctx, x: rect.minX - 3, y: rect.minY + visible - 2, w: rect.width + 6, theme: theme, tab: false)
        // A small marker under the bird the sign is talking for.
        if let slot = c.slot, roll > 0.5, slot < perched.count {
            let r = birdRect(slot)
            ctx.setFillColor(bubbleLook(c.kind).ink.cgColor)
            ctx.beginPath()
            ctx.move(to: CGPoint(x: r.midX - 5, y: perchY + 13)); ctx.addLine(to: CGPoint(x: r.midX + 5, y: perchY + 13)); ctx.addLine(to: CGPoint(x: r.midX, y: perchY + 7))
            ctx.closePath(); ctx.fillPath()
        }
        ctx.restoreGState()
        if roll > 0.5 { signRect = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: visible); signBird = c.id }
    }
    private var lastContent: (slot: Int?, who: String, kind: String, words: String, id: String?)?

    // Hovering a bird rolls the sign down for it; moving away rolls it back up a second later.
    private var tracking: NSTrackingArea?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = tracking { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(t)
        tracking = t
    }
    override func mouseMoved(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        // Only redraw when the bird under the pointer changes.
        if let i = birdAt(p) {
            if hoverId != perched[i].id || hoverUntil != .distantFuture { hoverId = perched[i].id; hoverUntil = .distantFuture; needsDisplay = true }
        } else if hoverUntil == .distantFuture { hoverUntil = Date().addingTimeInterval(0.6) }
    }
    override func mouseExited(with event: NSEvent) {
        if hoverUntil == .distantFuture { hoverUntil = Date().addingTimeInterval(0.6) }
    }

    /// The nest: a rope from the house, a woven twig cup, and today's eggs peeking over its rim.
    private func drawNest(_ ctx: CGContext) {
        let n = nestRect
        let ink = hexColor("#2a2433"), rope = hexColor("#c9b48a"), twigA = hexColor("#8a5a2b"), twigB = hexColor("#a8733c"), twigC = hexColor("#6b4423"), light = hexColor("#c99a5e")
        // Rope, from the house's floor to the nest's rim.
        ctx.setFillColor(ink.cgColor)
        ctx.fill(CGRect(x: n.midX - 1, y: houseRect.maxY - 2, width: 3, height: n.minY - houseRect.maxY + 4))
        ctx.setFillColor(rope.cgColor)
        ctx.fill(CGRect(x: n.midX, y: houseRect.maxY - 2, width: 1, height: n.minY - houseRect.maxY + 4))
        // Eggs first, so the rim covers their bottoms.
        let count = max(0, state.eggs - eggsInFlight)
        let drawn = min(count, 5)
        let startX = n.midX - CGFloat(drawn) * 3.5
        for i in 0..<drawn {
            let bump: CGFloat = i % 2 == 0 ? 0 : 1
            drawNestEgg(ctx, x: (startX + CGFloat(i) * 7).rounded(), y: n.minY - 4 + bump)
        }
        // The cup: an outlined bowl, rows of twigs in three browns.
        let rows: [(inset: CGFloat, color: NSColor)] = [(0, twigB), (1, twigA), (2, twigB), (3, twigC), (5, twigA)]
        for (y, row) in rows.enumerated() {
            let r = CGRect(x: n.minX + row.inset, y: n.minY + 2 + CGFloat(y) * 2, width: n.width - row.inset * 2, height: 2)
            ctx.setFillColor(ink.cgColor)
            ctx.fill(r.insetBy(dx: -1, dy: 0))
            ctx.setFillColor(row.color.cgColor)
            ctx.fill(r.insetBy(dx: 0.5, dy: 0.5))
            // Woven flecks.
            ctx.setFillColor(light.cgColor)
            var x = r.minX + CGFloat((y * 3) % 5) + 1
            while x < r.maxX - 2 { ctx.fill(CGRect(x: x, y: r.minY + 0.5, width: 2, height: 1)); x += 6 }
        }
        ctx.setFillColor(ink.cgColor)
        ctx.fill(CGRect(x: n.minX + 5, y: n.minY + 12, width: n.width - 10, height: 1))
        // Twig ends poking out of the rim.
        ctx.setFillColor(twigC.cgColor)
        ctx.fill(CGRect(x: n.minX - 3, y: n.minY + 1, width: 3, height: 1))
        ctx.fill(CGRect(x: n.maxX, y: n.minY + 3, width: 3, height: 1))
    }

    private func chip(_ text: String, at p: CGPoint) {
        let font = NSFont.systemFont(ofSize: 10, weight: .bold)
        let w = ceil((text as NSString).size(withAttributes: [.font: font]).width) + 10
        let r = CGRect(x: p.x, y: p.y, width: w, height: 15)
        hexColor("#2a2433").setFill()
        NSBezierPath(roundedRect: r, xRadius: 5, yRadius: 5).fill()
        (text as NSString).draw(at: CGPoint(x: r.minX + 5, y: r.minY + 1), withAttributes: [.font: font, .foregroundColor: hexColor("#fff7e6")])
    }

    // Drag the perch's tip to size it; drag the house anywhere (up and down, or across to the other side);
    // click the house, the nest or a bird.
    private enum Drag { case tip(startX: CGFloat, startLength: CGFloat), house(startY: CGFloat, startOrigin: CGFloat), bird(id: String, start: CGPoint), egg }
    private var drag: Drag?
    private var moved = false
    private var tipGrab: CGRect { CGRect(x: tipX - 10, y: perchY - 8, width: 20, height: 24) }
    private var nestGrab: CGRect { nestRect.insetBy(dx: -6, dy: -8) }

    /// The bird under a point on the perch (not one sitting on another's head).
    private func birdAt(_ p: CGPoint) -> Int? {
        perched.indices.first { birdRect($0).insetBy(dx: -4, dy: -4).contains(p) && !onTop.contains(perched[$0].id) && !away.contains(perched[$0].id) }
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        moved = false
        if tipGrab.contains(p) {
            drag = .tip(startX: NSEvent.mouseLocation.x, startLength: perchLength)
        } else if houseRect.contains(p) {
            drag = .house(startY: NSEvent.mouseLocation.y, startOrigin: window?.frame.minY ?? 0)
        } else if nestGrab.contains(p) && state.eggs - eggsInFlight > 0 {
            drag = .egg
        } else if let i = birdAt(p) {
            drag = .bird(id: perched[i].id, start: p)
        } else { drag = nil }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let d = drag else { return }
        let now = NSEvent.mouseLocation
        let p = convert(event.locationInWindow, from: nil)
        switch d {
        case let .tip(startX, startLength):
            moved = true
            let pulled = left ? now.x - startX : startX - now.x
            onLength?(max(120, min(340, startLength + pulled)))
        case let .house(startY, startOrigin):
            if abs(now.y - startY) > 4 { moved = true }
            if moved { onMoved?(startOrigin + now.y - startY) }
        case let .bird(id, start):
            // Bird Stack: pick the bird up and carry it.
            if hypot(p.x - start.x, p.y - start.y) > 4 { moved = true }
            if moved { carrying = (id, kindOf(id), p); needsDisplay = true }
        case .egg:
            // Egg Toss: the egg comes out on its band and follows your pointer anywhere on the screen.
            moved = true
            onTossAim?(now)
        }
    }

    override func mouseUp(with event: NSEvent) {
        defer { drag = nil; needsDisplay = true }
        let p = convert(event.locationInWindow, from: nil)
        if moved {
            switch drag {
            case .some(.house): onDropped?(NSEvent.mouseLocation)
            case let .some(.bird(id, _)):
                carrying = nil
                if let i = birdAt(p), perched[i].id != id { stack(id, on: perched[i].id) }
                else if let base = stacks.first(where: { entry in entry.value.contains { top in birdRectOf(top)?.contains(p) == true } })?.key { stack(id, on: base) }
            case .some(.egg):
                onTossRelease?()
            default: break
            }
            return
        }
        if houseRect.contains(p) { onHouse?(); return }
        if nestGrab.contains(p) { onNest?(); return }
        if let sign = signRect, sign.contains(p), let id = signBird { onBird?(id); return }
        guard let i = birdAt(p) else { return }
        let id = perched[i].id
        // Two clicks on the same bird within half a second is a double-click (counted here, not left to the panel).
        let double = event.clickCount >= 2 || (lastClick.map { $0.id == id && Date().timeIntervalSince($0.at) < 0.5 } ?? false)
        lastClick = (id, Date())
        if double {
            // Bird Choir: a double-click is a chirp, a happy hop and a note, not a trip to the chat.
            pendingOpen?.cancel()
            lastClick = nil
            hopUntil[id] = Date().addingTimeInterval(1.2)
            noteUntil[id] = Date().addingTimeInterval(0.9)
            onChirp?(perched[i].kind)
            needsDisplay = true
        } else {
            // One click opens the chat, once it's clear it wasn't the first half of a double-click.
            let open = DispatchWorkItem { [weak self] in self?.onBird?(id) }
            pendingOpen = open
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: open)
        }
    }

    /// Where a bird sitting on a stack is drawn, roughly (for dropping onto the top of a stack).
    private func birdRectOf(_ id: String) -> CGRect? {
        for (base, tops) in stacks {
            guard let k = tops.firstIndex(of: id), let i = perched.firstIndex(where: { $0.id == base }) else { continue }
            return birdRect(i).offsetBy(dx: 0, dy: -30 * CGFloat(k + 1)).insetBy(dx: -4, dy: -4)
        }
        return nil
    }

    /// Bird Stack: a bird lands on another's head. Four high and the tower topples.
    private func stack(_ id: String, on target: String) {
        let base = stacks.first { $0.value.contains(target) }?.key ?? target
        guard base != id else { return }
        // A bird that had its own stack drops it first.
        if stacks[id] != nil { topple(id) }
        stacks[base, default: []].append(id)
        if stackSince[base] == nil { stackSince[base] = Date() }
        onChirp?(kindOf(id))
        let height = (stacks[base]?.count ?? 0) + 1
        onStacked?(height)
        if height >= 5 { topple(base) }
    }

    private func topple(_ base: String) {
        guard let tops = stacks[base], let i = perched.firstIndex(where: { $0.id == base }) else { stacks[base] = nil; stackSince[base] = nil; return }
        let r = birdRect(i)
        for (k, id) in tops.enumerated() {
            falling.append((id, kindOf(id), CGPoint(x: r.minX, y: r.minY - 30 * CGFloat(k + 1)), Date(), k % 2 == 0 ? -1 : 1))
        }
        stacks[base] = nil
        stackSince[base] = nil
    }

    override func resetCursorRects() {
        addCursorRect(tipGrab, cursor: .resizeLeftRight)
        addCursorRect(nestGrab, cursor: .openHand)
    }
}

// ---- A bird off the perch: the chat you're in, or one that needs you ----

final class FlyerView: NSView {
    var bird: StageBird { didSet { needsDisplay = true } }
    var unit: CGFloat = 3
    var tick = 0
    var flip = false
    var asking = false { didSet { needsDisplay = true } }
    /// The home's label style, so a bird away from the perch holds up the same placard as the ones on it.
    var look = labelLook(homeThemes[0]) { didSet { needsDisplay = true } }
    var onTap: (() -> Void)?
    var onGo: (() -> Void)?
    var onDropped: ((CGPoint) -> Void)?

    /// Tall enough for the bird, the gap and the biggest question card (three lines) above it.
    static let size = NSSize(width: 280, height: 210)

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
        drawBird(ctx, kind: bird.kind, mood: bird.mood, tick: tick, x: r.minX, y: r.minY, unit: unit, helpers: bird.helpers, flip: flip, signs: false)
        ctx.setShouldAntialias(true)
        if asking && (bird.needs || !bird.ask.isEmpty) {
            drawAsk(above: r)
        } else if !bird.line.isEmpty || bird.needs {
            // The same placard as on the perch: red when it needs you.
            let flag: LabelFlag = bird.needs ? .needs : bird.mood == .knockedOut ? .out : bird.mood == .done ? .done : .none
            let text: String
            switch flag {
            case .needs: text = "Needs you"
            case .done: text = "Done ✓"
            case .out: text = bird.line.contains("back ") ? "Back at " + (bird.line.components(separatedBy: "back ").last ?? "") : "Out of juice"
            case .none:
                let first = bird.line.components(separatedBy: " · ").first ?? bird.line
                text = first.count > 24 ? String(first.prefix(23)) + "…" : first
            }
            let motion = birdMotion(bird.mood, tick: tick)
            drawLabel(ctx, x: r.midX, bottom: r.minY - 2 * unit - 2, head: r.minY + 2 * unit + CGFloat(motion.y + motion.bob) * unit, name: bird.isYou ? "You · \(bird.name)" : bird.name, text: text, look: look, flag: flag, battery: nil)
        }
    }

    /// The bubble that opens when you tap a bird that needs you: what it is asking, and a way to its chat.
    private func drawAsk(above r: CGRect) {
        let look = bubbleLook(bird.kind)
        let width: CGFloat = 232
        let title = NSAttributedString(string: bird.needs ? "\(bird.name) needs you" : "\(bird.name) is done", attributes: [.font: NSFont.systemFont(ofSize: 12, weight: .bold), .foregroundColor: look.ink])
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
/// A see-through window over everything that stays up while another app is in front (an NSPanel hides itself then
/// unless told not to, and Flockmind is rarely the app in front). Every window the birds use is made here.
func overlayPanel(size: NSSize) -> NSPanel {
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
    private var animTick = 0
    private var frameCount = 0

    var hidden = false { didSet { apply() } }
    var mode: BirdMode = .box { didSet { if mode != .fly { lap = nil } } }
    var dropPoint: CGPoint?
    var unit: CGFloat = 3 { didSet { for f in flyers.values { f.view.unit = unit; f.view.needsDisplay = true } } }
    /// How far down the screen's edge the home sits (its window's bottom), once you have moved it.
    var edgeY: CGFloat? { didSet { apply() } }
    /// Which edge the home holds on to.
    var side: Side = .right { didSet { home.side = side; apply() } }
    /// The front AI app's window, in screen points, so the bird can sit by its chat box.
    var chatWindow: CGRect?
    var onHouse: (() -> Void)?
    var onOpen: ((String) -> Void)?
    var onDropped: ((CGPoint) -> Void)?
    var onEdgeMoved: ((CGFloat) -> Void)?
    var onSide: ((Side) -> Void)?
    var onLength: ((CGFloat) -> Void)?
    /// What the nest lists when you tap it: today's finished tasks, newest first.
    var nestItems: () -> [(kind: String, text: String, chat: String, at: Date)] = { [] }

    private var you: StageBird?
    private var needy: [StageBird] = []
    // ---- Murmuration (Option+X): your agents out, following the pointer ----
    let murmur = Murmuration()
    let dance = Dance()

    /// Every kind of bird dances (the rare one only once you've earned it).
    func playDance(kinds: [String]) {
        guard !hidden, !murmur.isOut else { return }
        dance.play(kinds: kinds, from: homeDoorOnScreen())
    }
    /// Every agent in your list, with its bird (set by the app).
    var flockAgents: () -> [(id: String, kind: String)] = { [] }
    private var murmurHidden: [String] = []
    /// Bird Choir: a bird chirps (the app plays it when sounds are on).
    var onChirp: ((String) -> Void)?
    /// Egg Toss: your streak after each throw (0 after a miss), and Bird Stack: a stack's height.
    var onTossStreak: ((Int) -> Void)?
    var onStacked: ((Int) -> Void)?
    // ---- Egg Toss ----
    let toss = EggToss()
    private var asking = Set<String>()
    private var basePerched: [StageBird] = []

    init() {
        homePanel = overlayPanel(size: NSSize(width: HomeView.width(perch: 240), height: HomeView.height))
        homePanel.contentView = home
        home.onHouse = { [weak self] in self?.onHouse?() }
        home.onBird = { [weak self] id in self?.onOpen?(id) }
        home.onNest = { [weak self] in self?.toggleNestList() }
        home.onLength = { [weak self] length in
            guard let self = self else { return }
            self.home.perchLength = length
            self.onLength?(length)
            self.apply()
        }
        home.onMoved = { [weak self] y in self?.edgeY = y; self?.onEdgeMoved?(y) }
        home.onDropped = { [weak self] point in
            // Let go on the other half of the screen: the home moves to that side.
            guard let self = self, let screen = NSScreen.main else { return }
            let wanted: Side = point.x < screen.visibleFrame.midX ? .left : .right
            if wanted != self.side { self.side = wanted; self.onSide?(wanted) }
        }
        home.onChirp = { [weak self] kind in self?.onChirp?(kind) }
        dance.onChirp = { [weak self] kind in self?.onChirp?(kind) }
        home.onStacked = { [weak self] height in self?.onStacked?(height) }
        home.onTossAim = { [weak self] at in self?.toss.aim(at) }
        home.onTossRelease = { [weak self] in self?.toss.release() }
        toss.nest = { [weak self] in guard let self = self else { return .zero }; return self.onScreen(self.home.nestTop) }
        toss.door = { [weak self] in self?.homeDoorOnScreen() ?? .zero }
        toss.onChirp = { [weak self] in self?.onChirp?(self?.home.perched.randomElement()?.kind ?? "canary") }
        toss.onStreak = { [weak self] streak, _ in self?.onTossStreak?(streak) }
        toss.onEggOut = { [weak self] out in
            guard let self = self else { return }
            self.home.eggsInFlight = max(0, self.home.eggsInFlight + (out ? 1 : -1))
            self.home.needsDisplay = true
        }
        murmur.onHome = { [weak self] in
            guard let self = self else { return }
            // Everyone landed: the perch and any bird that was with you show again.
            self.home.away.subtract(self.murmurHidden)
            for id in self.murmurHidden { self.flyers[id]?.panel.alphaValue = 1 }
            self.murmurHidden = []
            self.home.needsDisplay = true
        }
        apply()
    }

    /// Option+X: calls your agents out, or sends them home.
    func toggleMurmuration() {
        if murmur.isOut { murmur.recall(); return }
        guard !hidden else { return }
        let door = homeDoorOnScreen()
        var agents: [(id: String, kind: String, at: CGPoint, home: CGPoint, perched: Bool)] = []
        for agent in flockAgents() {
            // A bird that needs you stays where it is: that's more important than play. At most twenty fly.
            if needy.contains(where: { $0.id == agent.id }) { continue }
            if agents.count >= 20 { break }
            if let f = flyers[agent.id] {
                let at = CGPoint(x: f.at.x, y: f.at.y)
                agents.append((agent.id, agent.kind, at, at, true))
            } else if let feet = home.birdFeet(agent.id) {
                let at = onScreen(feet)
                agents.append((agent.id, agent.kind, at, at, true))
            } else {
                agents.append((agent.id, agent.kind, door, door, false))
            }
        }
        guard !agents.isEmpty else { return }
        murmurHidden = agents.map { $0.id }
        for id in murmurHidden { home.away.insert(id); flyers[id]?.panel.alphaValue = 0 }
        home.needsDisplay = true
        murmur.start(agents)
    }

    /// Lays the home out on its edge of the main screen.
    func apply() {
        if hidden {
            homePanel.orderOut(nil)
            nestPanel?.orderOut(nil)
            for f in flyers.values { f.panel.orderOut(nil) }
            for id in Array(homing.keys) { landed(id) }
            return
        }
        guard let screen = NSScreen.main else { return }
        let area = screen.visibleFrame
        let size = NSSize(width: HomeView.width(perch: home.perchLength), height: HomeView.height)
        let wanted = edgeY ?? (area.maxY - size.height - area.height * 0.2)
        let y = min(max(wanted, area.minY), area.maxY - size.height)
        let x = side == .left ? area.minX : area.maxX - size.width
        homePanel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
        home.frame = NSRect(origin: .zero, size: size)
        home.window?.invalidateCursorRects(for: home)
        homePanel.orderFrontRegardless()
        // A bird whose card is open goes on top, so another bird's placard never covers the card.
        for (id, f) in flyers where !asking.contains(id) { f.panel.orderFrontRegardless() }
        for (id, f) in flyers where asking.contains(id) { f.panel.orderFrontRegardless() }
    }

    /// Hands the stage what to show now.
    func show(perched: [StageBird], extra: Int, you: StageBird?, needy: [StageBird], state: HomeState) {
        basePerched = perched
        home.needsNote = needy.first.map { (who: $0.name, kind: $0.kind, words: $0.ask.isEmpty ? $0.line.prefix(1).uppercased() + $0.line.dropFirst() : $0.ask, id: $0.id) }
        home.extra = extra
        home.state = state
        self.you = you
        self.needy = needy
        // A bird on the perch that starts needing you jumps off from its own spot, so you see which one it is.
        for bird in needy where flyers[bird.id] == nil { if let feet = home.birdFeet(bird.id) { jumpFrom[bird.id] = onScreen(feet) } }
        layoutPerch()
        var wanted = Set(needy.map { $0.id })
        if let you = you, !youIsPerched { wanted.insert(you.id) }
        for (id, f) in flyers where !wanted.contains(id) {
            flyers[id] = nil
            asking.remove(id)
            // A bird that needed you and got its answer, or your bird when you move to another chat, flies home.
            if !hidden { sendHome(id, f) } else { f.panel.orderOut(nil) }
        }
        var off = needy
        if let you = you, !youIsPerched { off.append(you) }
        for bird in off {
            var shown = bird
            if lap != nil && bird.id == you?.id { shown.mood = .onIt }
            if let f = flyers[bird.id] { f.view.bird = shown; f.view.look = labelLook(home.theme); f.view.asking = asking.contains(bird.id) && (bird.needs || !bird.ask.isEmpty) }
            else { landed(bird.id); makeFlyer(shown) }
            // A bird that follows your cursor lets every click through, so it never gets in your way.
            flyers[bird.id]?.panel.ignoresMouseEvents = mode == .cursor && !bird.needs
        }
    }

    // ---- Takes laps: the bird of your chat sits on the perch, now and then flies a lap, and lands back ----
    private struct Lap { var points: [CGPoint]; var start: Date; var length: Double }
    private var lap: Lap?
    private var nextLap = Date().addingTimeInterval(8)

    /// In "Takes laps" between laps, and always in "Stays home", the bird of your chat sits on the perch: first, and bigger.
    private var youIsPerched: Bool {
        guard let you = you, !you.needs else { return false }
        return mode == .home || (mode == .fly && lap == nil)
    }

    private func layoutPerch() {
        var list = basePerched
        // Your chat's bird comes first: next to the house, bigger than the rest, with its name showing.
        if youIsPerched, var you = you, !list.contains(where: { $0.id == you.id }) { you.isYou = true; list.insert(you, at: 0) }
        home.perched = list
    }

    private func startLap(_ bird: StageBird) {
        guard let feet = home.birdFeet(bird.id), let area = NSScreen.main?.visibleFrame else { return }
        let start = CGPoint(x: homePanel.frame.minX + feet.x, y: homePanel.frame.maxY - feet.y)
        // A different loop each time: three random stops somewhere on the screen, then home.
        let inset = area.insetBy(dx: 120, dy: 120)
        var points = [start, start]
        for _ in 0..<3 { points.append(CGPoint(x: CGFloat.random(in: inset.minX...inset.maxX), y: CGFloat.random(in: inset.minY...inset.maxY))) }
        points += [start, start]
        lap = Lap(points: points, start: Date(), length: Double.random(in: 7...10))
        layoutPerch()
        makeFlyer(bird)
        flyers[bird.id]?.at = start
        place(bird.id)
    }

    /// A smooth point along the lap (Catmull-Rom through its stops), at 0...1.
    private func lapPoint(_ l: Lap, _ p: Double) -> CGPoint {
        let n = l.points.count - 3
        let f = min(max(p, 0), 0.9999) * Double(n)
        let i = Int(f), t = CGFloat(f - Double(i))
        let p0 = l.points[i], p1 = l.points[i + 1], p2 = l.points[i + 2], p3 = l.points[i + 3]
        func c(_ a: CGFloat, _ b: CGFloat, _ cc: CGFloat, _ d: CGFloat) -> CGFloat {
            0.5 * (2 * b + (-a + cc) * t + (2 * a - 5 * b + 4 * cc - d) * t * t + (-a + 3 * b - 3 * cc + d) * t * t * t)
        }
        return CGPoint(x: c(p0.x, p1.x, p2.x, p3.x), y: c(p0.y, p1.y, p2.y, p3.y))
    }

    private func makeFlyer(_ bird: StageBird) {
        if bird.needs { onChirp?(bird.kind) }
        let view = FlyerView(bird: bird)
        view.unit = unit
        view.look = labelLook(home.theme)
        let panel = overlayPanel(size: FlyerView.size)
        panel.contentView = view
        let id = bird.id
        view.onTap = { [weak self] in
            guard let self = self, let f = self.flyers[id] else { return }
            // A bird that needs you, or one that's done and has its outcome to tell you: a tap opens its bubble.
            if f.view.bird.needs || !f.view.bird.ask.isEmpty {
                if self.asking.contains(id) { self.asking.remove(id) } else { self.asking.insert(id); f.panel.orderFrontRegardless() }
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
        // A new bird starts at the home's door, so it comes from the house; one that was on the perch jumps off from there.
        let start = jumpFrom.removeValue(forKey: bird.id) ?? homeDoorOnScreen()
        flyers[bird.id] = (panel, view, start)
        place(id)
        if !hidden {
            panel.orderFrontRegardless()
            for (other, f) in flyers where asking.contains(other) { f.panel.orderFrontRegardless() }
        }
    }

    /// The home's door, on the screen.
    func homeDoorOnScreen() -> CGPoint { onScreen(home.doorPoint) }
    private func onScreen(_ p: CGPoint) -> CGPoint { CGPoint(x: homePanel.frame.minX + p.x, y: homePanel.frame.maxY - p.y) }

    /// Where a bird is on the screen right now (its middle).
    func birdOnScreen(_ id: String) -> CGPoint? {
        if let f = flyers[id] { return CGPoint(x: f.at.x, y: f.at.y + 30) }
        if let c = home.birdCenter(id) { return onScreen(c) }
        return nil
    }

    // ---- An answered bird flies back: to its spot on the perch when it has one, else in at the door ----
    private var homing: [String: (panel: NSPanel, view: FlyerView, at: CGPoint, start: Date)] = [:]
    /// Where a bird that just started needing you was sitting on the perch, for its jump.
    private var jumpFrom: [String: CGPoint] = [:]

    private func sendHome(_ id: String, _ f: (panel: NSPanel, view: FlyerView, at: CGPoint)) {
        var bird = f.view.bird
        bird.needs = false; bird.ask = ""; bird.line = ""; bird.mood = .onIt
        f.view.asking = false
        f.view.bird = bird
        f.panel.ignoresMouseEvents = true
        homing[id] = (f.panel, f.view, f.at, Date())
        home.away.insert(id)
        home.needsDisplay = true
    }

    /// The bird is home (or is flying out again): its window goes and it shows on the perch.
    private func landed(_ id: String) {
        guard let h = homing.removeValue(forKey: id) else { return }
        h.panel.orderOut(nil)
        // (Still away while it's on a trip to the nest, or out with the murmuration: they bring it back.)
        if !trips.contains(where: { $0.id == id }) && !(murmur.isOut && murmurHidden.contains(id)) { home.away.remove(id) }
        home.needsDisplay = true
    }

    private func stepHoming(_ now: Date) {
        for (id, var h) in homing {
            let target = home.birdFeet(id).map { onScreen($0) } ?? homeDoorOnScreen()
            let dx = target.x - h.at.x, dy = target.y - h.at.y
            if hypot(dx, dy) < 6 || now.timeIntervalSince(h.start) > 3 { landed(id); continue }
            h.at = CGPoint(x: h.at.x + dx * 0.14, y: h.at.y + dy * 0.14)
            if abs(dx) > 3 { h.view.flip = dx < 0 }
            if frameCount % 5 == 0 { h.view.tick = animTick; h.view.needsDisplay = true }
            h.panel.setFrameOrigin(CGPoint(x: (h.at.x - FlyerView.size.width / 2).rounded(), y: (h.at.y - 2).rounded()))
            homing[id] = h
        }
    }

    // ---- A finished task: the bird flies down to the nest, lays its egg, and flies back ----
    private struct Trip { var id: String; var panel: NSPanel; var view: TripView; var from: CGPoint; var start: Date; var laid = false; var wasFlyer: Bool; var eggs = 1; var lane = 0 }
    private var trips: [Trip] = []

    func layEgg(from id: String, kind: String) {
        guard !hidden else { return }
        // One trip per bird at a time: a second egg from the same bird rides along (or, once the first has dropped, just lands).
        if let i = trips.firstIndex(where: { $0.id == id }) {
            if !trips[i].laid { trips[i].eggs += 1; home.eggsInFlight += 1; home.eggsLanding += 1 }
            return
        }
        guard let from = birdOnScreen(id) else { return }
        let view = TripView(kind: kind)
        let panel = overlayPanel(size: TripView.size)
        panel.contentView = view
        panel.ignoresMouseEvents = true
        let wasFlyer = flyers[id] != nil
        if wasFlyer { flyers[id]?.panel.alphaValue = 0 } else { home.away.insert(id) }
        home.eggsInFlight += 1
        home.eggsLanding += 1
        // Birds that finish together each get their own spot by the nest, never one on top of another.
        let used = Set(trips.map { $0.lane })
        var lane = 0
        while used.contains(lane) { lane += 1 }
        trips.append(Trip(id: id, panel: panel, view: view, from: from, start: Date(), wasFlyer: wasFlyer, lane: lane))
        panel.orderFrontRegardless()
        home.needsDisplay = true
    }

    private func stepTrips(_ now: Date) {
        let nest = onScreen(home.nestTop)
        var kept: [Trip] = []
        for var trip in trips {
            let t = now.timeIntervalSince(trip.start)
            let going = 1.1, hover = 0.7, back = 1.1
            var p = trip.from
            func arc(_ a: CGPoint, _ b: CGPoint, _ k: Double) -> CGPoint {
                let e = CGFloat(k < 0.5 ? 2 * k * k : 1 - pow(-2 * k + 2, 2) / 2)
                return CGPoint(x: a.x + (b.x - a.x) * e, y: a.y + (b.y - a.y) * e + CGFloat(sin(Double(e) * .pi)) * 40)
            }
            // The first bird hovers over the nest; the next ones beside it, toward the perch and a little higher.
            let toward: CGFloat = side == .left ? 1 : -1
            let above = CGPoint(x: nest.x + toward * CGFloat(trip.lane) * 30, y: nest.y + 16 + CGFloat(trip.lane) * 6)
            if t < going {
                p = arc(trip.from, above, t / going)
                trip.view.flip = above.x < trip.from.x
            } else if t < going + hover {
                p = CGPoint(x: above.x, y: above.y + CGFloat(sin(t * 12)) * 2)
                // Half way through hovering, the egg drops into the nest.
                if !trip.laid && t > going + hover / 2 {
                    trip.laid = true
                    onChirp?(trip.view.kind)
                    home.eggsInFlight = max(0, home.eggsInFlight - trip.eggs)
                    home.eggsLanding = max(0, home.eggsLanding - trip.eggs)
                    home.needsDisplay = true
                }
            } else if t < going + hover + back {
                p = arc(above, trip.from, (t - going - hover) / back)
                trip.view.flip = trip.from.x < above.x
            } else {
                trip.panel.orderOut(nil)
                if !trip.laid { home.eggsInFlight = max(0, home.eggsInFlight - trip.eggs); home.eggsLanding = max(0, home.eggsLanding - trip.eggs) }
                if trip.wasFlyer { flyers[trip.id]?.panel.alphaValue = 1 } else { home.away.remove(trip.id) }
                home.needsDisplay = true
                continue
            }
            trip.view.carrying = !trip.laid
            if frameCount % 4 == 0 { trip.view.tick += 1; trip.view.needsDisplay = true }
            trip.panel.setFrameOrigin(CGPoint(x: (p.x - TripView.size.width / 2).rounded(), y: (p.y - TripView.size.height / 2).rounded()))
            kept.append(trip)
        }
        trips = kept
    }

    // ---- Tap the nest: what got done today, in plain words ----
    private var nestPanel: NSPanel?

    private func toggleNestList() {
        if let panel = nestPanel, panel.isVisible { panel.orderOut(nil); return }
        let view = NestListView(items: Array(nestItems().prefix(8)))
        let size = view.fittingSize
        let panel = nestPanel ?? overlayPanel(size: size)
        panel.setContentSize(size)
        panel.contentView = view
        view.onClose = { [weak panel] in panel?.orderOut(nil) }
        // It opens under the home, below the "done" count (and below the sign while one hangs down), lined up with the
        // house's outer side, so it never covers the birds on the perch.
        var below = home.nestRect.maxY + 3 + 16 + 8
        if let sign = home.signBottom { below = max(below, sign + 8) }
        let house = home.houseRect
        let top = onScreen(CGPoint(x: side == .left ? house.minX : house.maxX, y: below))
        let area = NSScreen.main?.visibleFrame ?? .zero
        var x = side == .left ? top.x : top.x - size.width
        x = min(max(x, area.minX + 8), area.maxX - size.width - 8)
        let y = min(max(top.y - size.height, area.minY + 8), area.maxY - size.height - 8)
        panel.setFrameOrigin(CGPoint(x: x, y: y))
        panel.orderFrontRegardless()
        nestPanel = panel
    }

    /// Where the bird of the chat you're in wants to be (its feet), by your chosen mode.
    private func youTarget(_ bird: StageBird, t: Double) -> CGPoint {
        let area = NSScreen.main?.visibleFrame ?? .zero
        let busy = bird.mood == .working || bird.mood == .thinking || bird.mood == .onIt || bird.mood == .peck || bird.mood == .hum
        switch mode {
        case .cursor:
            let m = NSEvent.mouseLocation
            return CGPoint(x: m.x + 34, y: m.y - 66)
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
        let now = Date()
        let area = NSScreen.main?.visibleFrame ?? .zero
        if frameCount % 5 == 0 {
            animTick += 1
            home.tick = animTick
            home.state.t = t * 1000
            home.needsDisplay = true
        } else if home.animating {
            // The sign rolling up or down: smooth, every frame, until it settles.
            home.needsDisplay = true
        }
        for (i, bird) in needy.enumerated() {
            guard var f = flyers[bird.id] else { continue }
            let target = asking.contains(bird.id)
                ? CGPoint(x: area.midX + CGFloat(i) * 110, y: area.maxY - area.height * 0.42)
                : CGPoint(x: area.midX + CGFloat(i) * 110 + CGFloat(sin(t * 4 + Double(i))) * 6, y: area.maxY - area.height * 0.42 + CGFloat(sin(t * 5.5 + Double(i))) * 4)
            move(&f, toward: target, id: bird.id)
        }
        if mode == .fly, let bird = you, !bird.needs {
            if lap != nil && flyers[bird.id] == nil { lap = nil; layoutPerch() }
            if let l = lap, var f = flyers[bird.id] {
                // On a lap: follow the loop, then land back on the perch and stand there a while.
                let p = now.timeIntervalSince(l.start) / l.length
                if p >= 1 {
                    lap = nil
                    nextLap = now.addingTimeInterval(Double.random(in: 15...35))
                    f.panel.orderOut(nil)
                    flyers[bird.id] = nil
                    layoutPerch()
                } else {
                    let point = lapPoint(l, p)
                    if abs(point.x - f.at.x) > 1 { f.view.flip = point.x < f.at.x }
                    f.at = point
                    if frameCount % 3 == 0 { f.view.tick = animTick; f.view.needsDisplay = true }
                    flyers[bird.id] = f
                    place(bird.id)
                }
            } else if lap == nil && now >= nextLap && trips.isEmpty && !hidden {
                startLap(bird)
            }
        } else if let bird = you, var f = flyers[bird.id], !bird.needs, mode != .home {
            move(&f, toward: youTarget(bird, t: t), id: bird.id)
        }
        stepTrips(now)
        stepHoming(now)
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

/// A bird on its way to the nest, with its egg (perch size, wings going).
private final class TripView: NSView {
    static let size = NSSize(width: 44, height: 52)
    let kind: String
    var tick = 0
    var flip = false
    var carrying = true
    init(kind: String) { self.kind = kind; super.init(frame: NSRect(origin: .zero, size: TripView.size)) }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        drawBird(ctx, kind: kind, mood: .onIt, tick: tick, x: 6, y: 2, unit: 2, flip: flip)
        if carrying { drawNestEgg(ctx, x: 19, y: 43) }
    }
}

/// The list that opens when you tap the nest.
private final class NestListView: NSView {
    let items: [(kind: String, text: String, chat: String, at: Date)]
    var onClose: (() -> Void)?
    private let width: CGFloat = 300
    init(items: [(kind: String, text: String, chat: String, at: Date)]) {
        self.items = items
        super.init(frame: .zero)
        frame = NSRect(origin: .zero, size: fittingSize)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override var fittingSize: NSSize { NSSize(width: width, height: 44 + CGFloat(max(1, items.count)) * 38 + 10) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseUp(with event: NSEvent) { onClose?() }
    override func draw(_ dirtyRect: NSRect) {
        let box = bounds.insetBy(dx: 1, dy: 1)
        hexColor("#2a2433").setFill()
        NSBezierPath(roundedRect: box, xRadius: 10, yRadius: 10).fill()
        hexColor("#fffaf0").setFill()
        NSBezierPath(roundedRect: box.insetBy(dx: 2, dy: 2), xRadius: 8, yRadius: 8).fill()
        let title = NSAttributedString(string: items.isEmpty ? "Nothing in the nest yet" : "Done today", attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .bold), .foregroundColor: hexColor("#2a2433")])
        title.draw(at: CGPoint(x: 14, y: 12))
        let hint = NSAttributedString(string: "tap to close", attributes: [.font: NSFont.systemFont(ofSize: 10.5), .foregroundColor: hexColor("#8792a2")])
        hint.draw(at: CGPoint(x: width - 14 - hint.size().width, y: 15))
        if items.isEmpty {
            NSAttributedString(string: "Each finished task lands here as an egg.", attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: hexColor("#566273")]).draw(at: CGPoint(x: 14, y: 44))
            return
        }
        let clock = DateFormatter()
        clock.timeStyle = .short
        for (i, item) in items.enumerated() {
            let y = 40 + CGFloat(i) * 38
            if let ctx = NSGraphicsContext.current?.cgContext {
                ctx.setShouldAntialias(false)
                drawNestEgg(ctx, x: 14, y: y + 5, tint: bubbleLook(item.kind).bg)
                ctx.setShouldAntialias(true)
            }
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = .byTruncatingTail
            let time = NSAttributedString(string: clock.string(from: item.at), attributes: [.font: NSFont.systemFont(ofSize: 10.5), .foregroundColor: hexColor("#8792a2")])
            let tw = time.size().width
            time.draw(at: CGPoint(x: width - 14 - tw, y: y + 4))
            NSAttributedString(string: item.text, attributes: [.font: NSFont.systemFont(ofSize: 12.5, weight: .medium), .foregroundColor: hexColor("#2a2433"), .paragraphStyle: style])
                .draw(with: CGRect(x: 28, y: y + 2, width: width - 28 - 22 - tw, height: 18), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            // Which chat it came from, in that chat's own color.
            let chat = item.chat.hasPrefix("LF ") ? String(item.chat.dropFirst(3)) : item.chat
            NSAttributedString(string: chat, attributes: [.font: NSFont.systemFont(ofSize: 10.5, weight: .semibold), .foregroundColor: bubbleLook(item.kind).ink, .paragraphStyle: style])
                .draw(with: CGRect(x: 28, y: y + 19, width: width - 42, height: 15), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        }
    }
}


