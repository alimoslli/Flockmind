import AppKit

// Egg Toss, the hidden game in the nest. Press on the nest and pull: a big egg comes out on a stretchy band, and a
// dotted line shows where it will fly. Let go and it flies across the whole screen, spinning, bouncing off the edges.
// Catch it back in the nest to build a streak (every fifth catch in a row is a golden egg, with confetti). Miss, and
// the egg cracks, a chick pops out and waddles home.

final class EggToss {
    private enum State {
        case idle
        case aiming(CGPoint)
        case flying(at: CGPoint, v: CGVector, spin: CGFloat)
        case caught(Date)
        case cracked(at: CGPoint, start: Date)
    }

    private let panel: NSPanel
    private let view = TossView()
    private var state: State = .idle
    private var clock: Timer?
    private var screen = CGRect.zero
    private(set) var streak = 0
    var best = 0
    /// The nest's rim and the house's door, on the screen (the stage knows where they are).
    var nest: () -> CGPoint = { .zero }
    var door: () -> CGPoint = { .zero }
    var onChirp: (() -> Void)?
    /// Your streak after each throw; true when it's a new best.
    var onStreak: ((Int, Bool) -> Void)?
    /// The egg is out of the nest (true) or back (false), so the nest shows one less while it's out.
    var onEggOut: ((Bool) -> Void)?

    private static let most: CGFloat = 240
    private static let power: CGFloat = 0.11
    private static let gravity: CGFloat = 0.42

    var isBusy: Bool { if case .idle = state { return false }; return true }
    private var golden: Bool { streak > 0 && streak % 5 == 4 }

    init() {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.contentView = view
    }

    /// You're pulling the egg back to this point on the screen.
    func aim(_ at: CGPoint) {
        if case .flying = state { return }
        if case .idle = state {
            screen = NSScreen.main?.frame ?? .zero
            panel.setFrame(screen, display: false)
            view.frame = CGRect(origin: .zero, size: screen.size)
            panel.orderFrontRegardless()
            onEggOut?(true)
            run()
        }
        let n = nest(), dx = at.x - n.x, dy = at.y - n.y, d = hypot(dx, dy)
        state = .aiming(d > EggToss.most ? CGPoint(x: n.x + dx / d * EggToss.most, y: n.y + dy / d * EggToss.most) : at)
    }

    /// You let go: the egg flies, opposite to how far you pulled.
    func release() {
        guard case let .aiming(at) = state else { return }
        let n = nest(), pull = CGVector(dx: at.x - n.x, dy: at.y - n.y)
        if hypot(pull.dx, pull.dy) < 14 { finish(); return }
        state = .flying(at: at, v: CGVector(dx: -pull.dx * EggToss.power, dy: -pull.dy * EggToss.power), spin: 0)
    }

    private func run() {
        clock?.invalidate()
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.step() }
        RunLoop.main.add(timer, forMode: .common)
        clock = timer
    }

    private func step() {
        let n = nest()
        switch state {
        case .idle:
            return
        case let .aiming(at):
            view.scene = .aiming(egg: local(at), nest: local(n), path: path(from: at, v: CGVector(dx: -(at.x - n.x) * EggToss.power, dy: -(at.y - n.y) * EggToss.power)), golden: golden)
        case let .flying(at, v, spin):
            var p = at, vel = v
            vel.dy -= EggToss.gravity
            let before = p
            p.x += vel.dx; p.y += vel.dy
            // Bounce off the screen's sides and top.
            if p.x < screen.minX + 12 { p.x = screen.minX + 12; vel.dx = abs(vel.dx) * 0.7 }
            if p.x > screen.maxX - 12 { p.x = screen.maxX - 12; vel.dx = -abs(vel.dx) * 0.7 }
            if p.y > screen.maxY - 12 { p.y = screen.maxY - 12; vel.dy = -abs(vel.dy) * 0.6 }
            let caught = vel.dy < 0 && before.y >= n.y - 4 && p.y <= n.y + 6 && abs(p.x - n.x) < 26
            if caught {
                streak += 1
                let isBest = streak > best
                if isBest { best = streak }
                onChirp?()
                onStreak?(streak, isBest)
                state = .caught(Date())
                view.burst(at: local(n), streak: streak, best: isBest, confetti: streak % 5 == 0)
                return
            }
            if p.y < screen.minY + 14 || p.y < n.y - 520 {
                streak = 0
                onStreak?(0, false)
                state = .cracked(at: CGPoint(x: p.x, y: max(screen.minY + 14, p.y)), start: Date())
                return
            }
            state = .flying(at: p, v: vel, spin: spin + vel.dx * 0.03)
            view.scene = .flying(egg: local(p), spin: spin, golden: golden)
        case let .caught(start):
            let t = Date().timeIntervalSince(start)
            view.scene = .caught(t: t)
            if t > 1.3 { finish() }
        case let .cracked(at, start):
            // The shell breaks, a chick hops out and waddles to the house's door.
            let t = Date().timeIntervalSince(start)
            let d = door()
            let walk = CGFloat(max(0, min(1, (t - 0.45) / 1.4)))
            let chick = CGPoint(x: at.x + (d.x - at.x) * walk, y: at.y + (d.y - at.y) * walk + abs(sin(t * 14)) * 5)
            view.scene = .cracked(shell: local(at), chick: local(chick), t: t)
            if t > 2.0 { finish() }
        }
        view.needsDisplay = true
    }

    /// Where the egg will go if you let go now: the first second and a half of its flight, as dots.
    private func path(from: CGPoint, v: CGVector) -> [CGPoint] {
        var p = from, vel = v, dots: [CGPoint] = []
        for i in 0..<90 {
            vel.dy -= EggToss.gravity
            p.x += vel.dx; p.y += vel.dy
            if i % 4 == 0 { dots.append(local(p)) }
        }
        return dots
    }

    /// A screen point in the view's own points (it runs downward, like the drawings).
    private func local(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x - screen.minX, y: screen.maxY - p.y) }

    private func finish() {
        clock?.invalidate()
        clock = nil
        state = .idle
        view.scene = .none
        view.needsDisplay = true
        panel.orderOut(nil)
        onEggOut?(false)
    }
}

private final class TossView: NSView {
    enum Scene {
        case none
        case aiming(egg: CGPoint, nest: CGPoint, path: [CGPoint], golden: Bool)
        case flying(egg: CGPoint, spin: CGFloat, golden: Bool)
        case caught(t: Double)
        case cracked(shell: CGPoint, chick: CGPoint, t: Double)
    }
    var scene: Scene = .none
    private var popAt = CGPoint.zero
    private var popText = ""
    private var confetti: [(x: CGFloat, y: CGFloat, vx: CGFloat, vy: CGFloat, c: NSColor)] = []
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }

    func burst(at: CGPoint, streak: Int, best: Bool, confetti big: Bool) {
        popAt = at
        popText = best && streak > 1 ? "Streak \(streak) · New best!" : (streak == 1 ? "Nice catch!" : "Streak \(streak)")
        if big {
            let colors: [NSColor] = [.systemPink, .systemYellow, .systemTeal, .systemOrange, .systemPurple]
            confetti = (0..<50).map { k in (at.x, at.y, CGFloat.random(in: -7...7), CGFloat.random(in: -14 ... -5), colors[k % colors.count]) }
        }
    }

    private func egg(_ ctx: CGContext, at p: CGPoint, spin: CGFloat, golden: Bool) {
        ctx.saveGState()
        ctx.translateBy(x: p.x, y: p.y)
        ctx.rotate(by: spin)
        ctx.scaleBy(x: 4, y: 4)
        ctx.setShouldAntialias(false)
        drawNestEgg(ctx, x: -3, y: -3.5, tint: golden ? hexColor("#ffcf3f") : nil)
        ctx.restoreGState()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        switch scene {
        case .none:
            break
        case let .aiming(e, n, path, golden):
            // The dotted flight, fading out.
            for (i, d) in path.enumerated() {
                ctx.setFillColor(NSColor.white.withAlphaComponent(0.85 - CGFloat(i) * 0.03).cgColor)
                ctx.fillEllipse(in: CGRect(x: d.x - 2.5, y: d.y - 2.5, width: 5, height: 5))
                ctx.setStrokeColor(hexColor("#2a2433").withAlphaComponent(0.5).cgColor)
                ctx.strokeEllipse(in: CGRect(x: d.x - 2.5, y: d.y - 2.5, width: 5, height: 5))
            }
            // The stretchy band, from both sides of the nest to the egg.
            ctx.setLineWidth(3)
            ctx.setStrokeColor(hexColor("#8a5a2b").cgColor)
            for side in [-20, 20] as [CGFloat] {
                ctx.move(to: CGPoint(x: n.x + side, y: n.y))
                ctx.addLine(to: e)
            }
            ctx.strokePath()
            egg(ctx, at: e, spin: 0, golden: golden)
        case let .flying(e, spin, golden):
            egg(ctx, at: e, spin: spin, golden: golden)
        case let .caught(t):
            // A ring of light at the nest and the streak.
            let r = CGFloat(t) * 90
            ctx.setStrokeColor(hexColor("#ffcf3f").withAlphaComponent(max(0, 1 - CGFloat(t))).cgColor)
            ctx.setLineWidth(4)
            ctx.strokeEllipse(in: CGRect(x: popAt.x - r, y: popAt.y - r * 0.6, width: r * 2, height: r * 1.2))
            let words = NSAttributedString(string: popText, attributes: [.font: NSFont.systemFont(ofSize: 15, weight: .heavy), .foregroundColor: NSColor.white,
                                                                         .strokeColor: hexColor("#2a2433"), .strokeWidth: -4])
            let size = words.size()
            words.draw(at: CGPoint(x: min(bounds.width - size.width - 8, max(8, popAt.x - size.width / 2)), y: popAt.y - 60 - CGFloat(t) * 30))
            for i in confetti.indices {
                confetti[i].vy += 0.4
                confetti[i].x += confetti[i].vx
                confetti[i].y += confetti[i].vy
                ctx.setFillColor(confetti[i].c.cgColor)
                ctx.fill(CGRect(x: confetti[i].x, y: confetti[i].y, width: 5, height: 5))
            }
        case let .cracked(shell, chick, t):
            ctx.setShouldAntialias(false)
            // Two shell halves rocking apart.
            let open = CGFloat(min(1, t / 0.4)) * 8
            ctx.saveGState(); ctx.translateBy(x: shell.x - open, y: shell.y); ctx.rotate(by: -0.4 * open / 8); ctx.scaleBy(x: 4, y: 4)
            ctx.setFillColor(hexColor("#2a2433").cgColor); ctx.fill(CGRect(x: -3, y: 0, width: 3, height: 3))
            ctx.setFillColor(hexColor("#fbf1dc").cgColor); ctx.fill(CGRect(x: -2.5, y: 0.5, width: 2.5, height: 2))
            ctx.restoreGState()
            ctx.saveGState(); ctx.translateBy(x: shell.x + open, y: shell.y); ctx.rotate(by: 0.4 * open / 8); ctx.scaleBy(x: 4, y: 4)
            ctx.setFillColor(hexColor("#2a2433").cgColor); ctx.fill(CGRect(x: 0, y: 0, width: 3, height: 3))
            ctx.setFillColor(hexColor("#fbf1dc").cgColor); ctx.fill(CGRect(x: 0, y: 0.5, width: 2.5, height: 2))
            ctx.restoreGState()
            // The chick: a little yellow one, waddling home.
            if t > 0.3 { drawChick(ctx, kind: "canary", x: chick.x - 8, y: chick.y - 20, unit: 2, hop: Int(t * 8) % 2 == 0) }
        }
    }
}
