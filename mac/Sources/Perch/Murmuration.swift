import AppKit
import Carbon

// Murmuration: Option+X calls your agents out (the ones in your FlockAgents list, sleeping ones too) and they swirl
// after your pointer as one flock. Move fast and the slower ones get shaken loose, then catch up. Click near them and
// they split apart for a moment. Option+X again and they fly home: the ones from the perch land back on their spots,
// the rest go back in through the door.
//
// It floats over everything and never takes a click from you (clicks are only watched, never caught). Each bird is
// drawn once into a picture and moved as a layer, so the Mac's graphics chip does the work.

/// Option+X anywhere on the Mac. A registered shortcut needs no permission. (Option+Z and Option+M are taken by the
/// owner's other apps and are never claimed.)
final class GlobalHotKey {
    private var ref: EventHotKeyRef?
    private static var action: (() -> Void)?

    init(keyCode: UInt32, modifiers: UInt32, action: @escaping () -> Void) {
        GlobalHotKey.action = action
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { GlobalHotKey.action?() }
            return noErr
        }, 1, &type, nil, nil)
        let id = EventHotKeyID(signature: OSType(0x464C_4B41), id: 1) // "FLKA"
        RegisterEventHotKey(keyCode, modifiers, id, GetApplicationEventTarget(), 0, &ref)
    }

    deinit { if let ref = ref { UnregisterEventHotKey(ref) } }
}

final class Murmuration {
    /// One bird in the flock. `home` is where it lands when it goes back: its spot on the perch, or the door.
    private struct Bird {
        let id: String
        let layer: CALayer
        let frames: [CGImage]
        var x: CGFloat, y: CGFloat, vx: CGFloat = 0, vy: CGFloat = 0
        var home: CGPoint
        var fromPerch: Bool
        var delay: Int
        var pull: CGFloat
        var size: CGFloat
        var split = 0
        var landed = false
    }

    private let panel: NSPanel
    private let root = CALayer()
    private var birds: [Bird] = []
    private var returning = false
    private var frame = 0
    private var lastPointer = CGPoint.zero
    private var pointerMovedAt = Date()
    private var clickWatch: Any?
    private var localClickWatch: Any?
    private let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    private static var spriteCache: [String: [CGImage]] = [:]
    private var clock: Timer?

    var isOut: Bool { !birds.isEmpty }
    /// Called when the last bird is home, so the stage shows them on the perch again.
    var onHome: (() -> Void)?

    init() {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        let view = NSView()
        view.wantsLayer = true
        view.layer = root
        root.isGeometryFlipped = false
        panel.contentView = view
    }

    /// Two frames of a bird in a mood (wings up and down when flying), drawn once.
    static func frames(_ kind: String, mood: Mood = .onIt) -> [CGImage] {
        let key = kind + "/" + String(describing: mood)
        if let cached = spriteCache[key] { return cached }
        let unit: CGFloat = 2.5
        let size = NSSize(width: 16 * unit, height: 22 * unit)
        let made: [CGImage] = [0, 1].compactMap { tick in
            let image = NSImage(size: size, flipped: true) { _ in
                guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
                drawBird(ctx, kind: kind, mood: mood, tick: tick, x: 0, y: 2 * unit, unit: unit)
                return true
            }
            var rect = CGRect(origin: .zero, size: size)
            return image.cgImage(forProposedRect: &rect, context: nil, hints: [.ctm: NSAffineTransform(transform: AffineTransform(scale: 2))])
        }
        spriteCache[key] = made
        return made
    }

    /// Calls the flock out. `agents`: every agent in your list, with its bird, where it sits now and where it goes home.
    func start(_ agents: [(id: String, kind: String, at: CGPoint, home: CGPoint, perched: Bool)]) {
        guard !agents.isEmpty, let screen = NSScreen.main else { return }
        let area = screen.frame
        panel.setFrame(area, display: false)
        root.frame = CGRect(origin: .zero, size: area.size)
        root.sublayers?.forEach { $0.removeFromSuperlayer() }
        returning = false
        birds = agents.enumerated().map { i, agent in
            let frames = Murmuration.frames(agent.kind)
            let layer = CALayer()
            layer.contents = frames.first
            layer.magnificationFilter = .nearest
            layer.bounds = CGRect(x: 0, y: 0, width: 40, height: 55)
            layer.anchorPoint = CGPoint(x: 0.5, y: 0)
            root.addSublayer(layer)
            let local = CGPoint(x: agent.at.x - area.minX, y: agent.at.y - area.minY)
            let home = CGPoint(x: agent.home.x - area.minX, y: agent.home.y - area.minY)
            // Perched birds lift off at once; the sleepers wake and come out of the door one by one.
            return Bird(id: agent.id, layer: layer, frames: frames, x: local.x, y: local.y, vx: -3 - CGFloat.random(in: 0...3), vy: 2 + CGFloat.random(in: 0...3),
                        home: home, fromPerch: agent.perched, delay: agent.perched ? 0 : 4 + i * 3,
                        pull: 0.35 + CGFloat.random(in: 0...0.5), size: agent.perched ? 1 : 0)
        }
        lastPointer = NSEvent.mouseLocation
        pointerMovedAt = Date()
        panel.orderFrontRegardless()
        // Clicks are only watched (never caught): a click near the flock splits it up for a moment.
        clickWatch = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] _ in self?.clicked(NSEvent.mouseLocation) }
        localClickWatch = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] event in self?.clicked(NSEvent.mouseLocation); return event }
        // Its own sixty-a-second clock while the flock is out; none at all when it isn't.
        clock?.invalidate()
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.step() }
        RunLoop.main.add(timer, forMode: .common)
        clock = timer
    }

    /// Sends everyone home.
    func recall() { returning = true }

    private func clicked(_ at: CGPoint) {
        guard !returning, let area = NSScreen.main?.frame else { return }
        let p = CGPoint(x: at.x - area.minX, y: at.y - area.minY)
        guard birds.contains(where: { hypot($0.x - p.x, $0.y + 25 - p.y) < 140 }) else { return }
        for i in birds.indices {
            let dx = birds[i].x - p.x, dy = birds[i].y - p.y, d = max(1, hypot(dx, dy)), push = 9 + CGFloat.random(in: 0...5)
            birds[i].vx = dx / d * push + CGFloat.random(in: -2...2)
            birds[i].vy = dy / d * push + CGFloat.random(in: -2...2)
            birds[i].split = 30 + Int.random(in: 0...25)
        }
    }

    /// One frame.
    func step() {
        guard !birds.isEmpty, let area = NSScreen.main?.frame else { return }
        frame += 1
        let maxSpeed: CGFloat = calm ? 5 : 11, maxForce: CGFloat = calm ? 0.3 : 0.55
        let mouse = NSEvent.mouseLocation
        if hypot(mouse.x - lastPointer.x, mouse.y - lastPointer.y) > 1 { pointerMovedAt = Date() }
        lastPointer = mouse
        // A still pointer: the target drifts in a slow loop around it, so the flock keeps swirling.
        let t = Date().timeIntervalSinceReferenceDate
        let idle = Date().timeIntervalSince(pointerMovedAt) > 2.5
        let target = CGPoint(x: mouse.x - area.minX + (idle ? CGFloat(cos(t / 0.9)) * 140 : 0), y: mouse.y - area.minY + (idle ? CGFloat(sin(t / 0.7)) * 80 : 0))
        let snapshot = birds
        var allHome = true
        for i in birds.indices {
            var b = birds[i]
            if b.landed { continue }
            allHome = false
            if b.delay > 0 { b.delay -= 1; birds[i] = b; continue }
            if returning {
                // Home: straight to its spot, slowing to land; sleepers shrink back through the door.
                let dx = b.home.x - b.x, dy = b.home.y - b.y, d = hypot(dx, dy)
                let want = min(maxSpeed * 0.8, d / 8)
                b.vx += ((d > 0 ? dx / d : 0) * want - b.vx) * 0.12
                b.vy += ((d > 0 ? dy / d : 0) * want - b.vy) * 0.12
                if !b.fromPerch && d < 40 { b.size = max(0, b.size - 0.08) }
                if d < 3 { b.landed = true; b.layer.isHidden = true; birds[i] = b; continue }
            } else {
                b.size = min(1, b.size + 0.08)
                if b.split > 0 {
                    b.split -= 1; b.vx *= 0.96; b.vy *= 0.96
                } else {
                    // Keep apart, match neighbours, stay together; plus each bird's own pull toward the pointer.
                    var sx: CGFloat = 0, sy: CGFloat = 0, ax: CGFloat = 0, ay: CGFloat = 0, cx: CGFloat = 0, cy: CGFloat = 0, n: CGFloat = 0
                    for o in snapshot where o.id != b.id && o.delay == 0 && !o.landed {
                        let dx = o.x - b.x, dy = o.y - b.y, d2 = dx * dx + dy * dy
                        if d2 > 90 * 90 { continue }
                        n += 1; ax += o.vx; ay += o.vy; cx += o.x; cy += o.y
                        if d2 < 30 * 30 { let d = max(1, sqrt(d2)); sx -= dx / d / d * 30; sy -= dy / d / d * 30 }
                    }
                    var fx = sx * 1.6, fy = sy * 1.6
                    if n > 0 { fx += (ax / n - b.vx) * 0.05 + (cx / n - b.x) * 0.004; fy += (ay / n - b.vy) * 0.05 + (cy / n - b.y) * 0.004 }
                    let dx = target.x - b.x, dy = target.y - b.y, d = max(1, hypot(dx, dy))
                    fx += dx / d * b.pull; fy += dy / d * b.pull
                    if d < 160 { let way: CGFloat = i % 2 == 0 ? 1 : -1; fx += -dy / d * 0.55 * way; fy += dx / d * 0.55 * way }
                    let f = hypot(fx, fy)
                    if f > maxForce { fx = fx / f * maxForce; fy = fy / f * maxForce }
                    b.vx += fx; b.vy += fy
                }
            }
            let speed = hypot(b.vx, b.vy), cap = b.split > 0 ? maxSpeed * 2.2 : maxSpeed
            if speed > cap { b.vx = b.vx / speed * cap; b.vy = b.vy / speed * cap }
            b.x += b.vx; b.y += b.vy
            if !returning {
                // Never off the screen.
                if b.x < 12 { b.x = 12; b.vx = abs(b.vx) }
                if b.x > area.width - 12 { b.x = area.width - 12; b.vx = -abs(b.vx) }
                if b.y < 12 { b.y = 12; b.vy = abs(b.vy) }
                if b.y > area.height - 60 { b.y = area.height - 60; b.vy = -abs(b.vy) }
            }
            birds[i] = b
        }
        // Draw: move the layers (no animation of their own), flap the wings, face the way they fly.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for b in birds where !b.landed {
            b.layer.isHidden = b.delay > 0 || b.size < 0.02
            b.layer.position = CGPoint(x: b.x, y: b.y)
            let flapping = (frame / 4 + abs(b.id.hashValue % 3)) % 2
            b.layer.contents = b.frames.count > 1 ? b.frames[flapping] : b.frames.first
            let tilt = max(-0.45, min(0.45, b.vy * 0.05))
            var transform = CATransform3DMakeScale(b.vx < -0.3 ? -b.size : b.size, b.size, 1)
            transform = CATransform3DRotate(transform, b.vx < -0.3 ? -tilt : tilt, 0, 0, 1)
            b.layer.transform = transform
        }
        CATransaction.commit()
        if allHome { finish() }
    }

    private func finish() {
        clock?.invalidate()
        clock = nil
        if let w = clickWatch { NSEvent.removeMonitor(w) }
        if let w = localClickWatch { NSEvent.removeMonitor(w) }
        clickWatch = nil; localClickWatch = nil
        birds = []
        root.sublayers?.forEach { $0.removeFromSuperlayer() }
        panel.orderOut(nil)
        onHome?()
    }
}


// ---- The dance: the Flock Party ----
// A show across the whole screen, on a half-second beat: the lights go down and a pixel disco ball lowers, sweeping
// coloured beams; the birds burst out of the home into a spinning ring, snap into a star while fireworks pop, chase
// each other in a figure eight while balloons float up, sweep across the top in a V, and gather into a heart as a
// big firework, confetti and ribbons rain down. Then a bow, the lights come up, and everyone flies home. One bird
// chirps on each beat, a different one each time, so the beat is a little tune.
final class Dance {
    private let panel: NSPanel
    private let view = PartyView()
    private var clock: Timer?
    var isOn: Bool { clock != nil }
    var onChirp: ((String) -> Void)?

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

    func play(kinds: [String], from doorOnScreen: CGPoint) {
        guard !isOn, let area = NSScreen.main?.frame else { return }
        panel.setFrame(area, display: false)
        view.frame = CGRect(origin: .zero, size: area.size)
        view.start(kinds: kinds, door: CGPoint(x: doorOnScreen.x - area.minX, y: area.maxY - doorOnScreen.y))
        view.onBeat = { [weak self] kind in self?.onChirp?(kind) }
        panel.orderFrontRegardless()
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            if self.view.step() { self.view.needsDisplay = true } else { self.stop() }
        }
        RunLoop.main.add(timer, forMode: .common)
        clock = timer
    }

    private func stop() {
        clock?.invalidate()
        clock = nil
        panel.orderOut(nil)
    }
}

private final class PartyView: NSView {
    private struct Bird { let kind: String; let frames: [CGImage]; let i: Int; var x: CGFloat; var y: CGFloat; var px: CGFloat = 0; var size: CGFloat = 0; let phase: Double }
    private struct Spark { var x, y, vx, vy, life: CGFloat; let c: NSColor }
    private struct Balloon { let x0: CGFloat; var y: CGFloat; let c: NSColor; let sway: Double }
    private struct Bit { var x, y, vx, vy: CGFloat; let c: NSColor; let s: Double }
    private struct Ribbon { let x: CGFloat; var y: CGFloat; let c: NSColor; let ph: Double }

    private var birds: [Bird] = []
    private var sparks: [Spark] = [], balloons: [Balloon] = [], confetti: [Bit] = [], ribbons: [Ribbon] = []
    private var start = Date()
    private var door = CGPoint.zero
    private var lastBeat = -1
    private var t: Double = 0
    var onBeat: ((String) -> Void)?

    private let beat = 0.5
    private let colors: [NSColor] = ["#ff5d8f", "#ffd23f", "#3ec9c1", "#ff8a3d", "#9b6dff", "#5cd67a", "#4fa3ff"].map { hexColor($0) }
    // The show's timeline, in seconds.
    private let tRing = 2.6, tStar = 7.0, tEight = 10.5, tVee = 14.0, tHeart = 16.5, tBow = 19.5, tHome = 21.0, tEnd = 23.5, tOut = 1.2

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }

    func start(kinds: [String], door: CGPoint) {
        self.door = door
        birds = kinds.enumerated().map { i, kind in Bird(kind: kind, frames: Murmuration.frames(kind), i: i, x: door.x, y: door.y, phase: Double.random(in: 0...6.28)) }
        sparks = []; balloons = []; confetti = []; ribbons = []
        lastBeat = -1
        start = Date()
    }

    private var W: CGFloat { bounds.width }
    private var H: CGFloat { bounds.height }
    private var cx: CGFloat { W / 2 }
    private var cy: CGFloat { H * 0.54 }
    private var R: CGFloat { min(W * 0.36, H * 0.34) }
    private var N: CGFloat { CGFloat(max(1, birds.count)) }

    // The shapes the flock makes: where bird i is at time u into that part.
    private func ring(_ i: Int, _ u: Double) -> CGPoint {
        let a = Double(i) / Double(N) * .pi * 2 + u * 0.9
        return CGPoint(x: cx + CGFloat(cos(a)) * R, y: cy + CGFloat(sin(a)) * R * 0.8)
    }
    private func star(_ i: Int, _ u: Double) -> CGPoint {
        let s = CGFloat(i) / N * 10, k = Int(s), f = s - CGFloat(k)
        func corner(_ c: Int) -> CGPoint {
            let a = -Double.pi / 2 + Double(c) * .pi / 5, r = c % 2 == 0 ? R * 1.05 : R * 0.45
            return CGPoint(x: CGFloat(cos(a)) * r, y: CGFloat(sin(a)) * r)
        }
        let p1 = corner(k), p2 = corner(k + 1), pulse = 1 + 0.08 * CGFloat(abs(sin(u * .pi * 2)))
        return CGPoint(x: cx + (p1.x + (p2.x - p1.x) * f) * pulse, y: cy + (p1.y + (p2.y - p1.y) * f) * pulse)
    }
    private func eight(_ i: Int, _ u: Double) -> CGPoint {
        let v = u * 1.4 - Double(i) * 0.16, a = min(W * 0.42, H * 0.75), d = 1 + sin(v) * sin(v)
        return CGPoint(x: cx + a * CGFloat(cos(v) / d), y: cy + a * CGFloat(sin(v) * cos(v) / d))
    }
    private func vee(_ i: Int, _ u: Double) -> CGPoint {
        let lead = -200 + CGFloat((u * 260).truncatingRemainder(dividingBy: Double(W + 600)))
        let row = CGFloat((i + 1) / 2), side: CGFloat = i % 2 == 1 ? -1 : 1
        return CGPoint(x: lead - row * 46, y: H * 0.24 + side * row * 30 + CGFloat(sin(u * 3 + Double(i))) * 3)
    }
    private func heart(_ i: Int, _ u: Double) -> CGPoint {
        let v = Double(i) / Double(N) * .pi * 2, s = min(W / 42, H / 50) * (1 + 0.05 * CGFloat(abs(sin(u * .pi * 2))))
        let x = 16 * pow(sin(v), 3), y = 13 * cos(v) - 5 * cos(2 * v) - 2 * cos(3 * v) - cos(4 * v)
        return CGPoint(x: cx + CGFloat(x) * s, y: H * 0.47 - 2.5 * s - CGFloat(y) * s)
    }

    private func target(_ b: Bird) -> CGPoint {
        if t - tOut - Double(b.i) * 0.07 < 0 { return door }
        if t < tStar { return ring(b.i, t - tRing) }
        if t < tEight { return star(b.i, t - tStar) }
        if t < tVee { return eight(b.i, t - tEight) }
        if t < tHeart { return vee(b.i, t - tVee) }
        if t < tHome { return heart(b.i, t - tHeart) }
        return door
    }

    private func firework(_ x: CGFloat, _ y: CGFloat, big: Bool) {
        let c = colors.randomElement()!, n = big ? 70 : 34
        for k in 0..<n {
            let a = Double.random(in: 0...(2 * .pi)), v = CGFloat(big ? 3 : 2) + CGFloat.random(in: 0...(big ? 4 : 2.6))
            sparks.append(Spark(x: x, y: y, vx: CGFloat(cos(a)) * v, vy: CGFloat(sin(a)) * v, life: 1, c: big && k % 3 == 0 ? colors[k % colors.count] : c))
        }
    }

    /// Moves everything one frame. False when the show is over.
    func step() -> Bool {
        t = Date().timeIntervalSince(start)
        if t > tEnd { return false }
        // On each beat: a chirp (a different bird each time), and the part's own surprise.
        if t > tRing && t < tBow {
            let b = Int((t - tRing) / beat)
            if b != lastBeat {
                lastBeat = b
                if !birds.isEmpty { onBeat?(birds[b % birds.count].kind) }
                if t > tStar && t < tEight { firework(80 + CGFloat.random(in: 0...max(1, W - 160)), 60 + CGFloat.random(in: 0...(H * 0.45)), big: false) }
                if t > tEight && t < tVee && b % 2 == 0 { balloons.append(Balloon(x0: 40 + CGFloat.random(in: 0...max(1, W - 80)), y: H + 30, c: colors.randomElement()!, sway: Double.random(in: 0...6))) }
                if t >= tHeart + 0.6 && confetti.isEmpty {
                    firework(cx, cy - 40, big: true)
                    for k in 0..<120 { confetti.append(Bit(x: CGFloat.random(in: 0...W), y: -CGFloat.random(in: 0...(H * 0.5)), vx: CGFloat.random(in: -0.75...0.75), vy: 1.5 + CGFloat.random(in: 0...2.5), c: colors[k % colors.count], s: Double.random(in: 0...6))) }
                    for k in 0..<9 { ribbons.append(Ribbon(x: (CGFloat(k) + 0.5) * W / 9, y: -40 - CGFloat.random(in: 0...200), c: colors[k % colors.count], ph: Double.random(in: 0...6))) }
                }
            }
        }
        for i in birds.indices {
            var b = birds[i]
            let p = target(b)
            if t >= tOut + Double(b.i) * 0.07 && t < tHome { b.size = min(1, b.size + 0.08) }
            if t >= tHome && hypot(b.x - door.x, b.y - door.y) < 40 { b.size = max(0, b.size - 0.08) }
            b.px = b.x
            let ease: CGFloat = t < tRing ? 0.07 : 0.1
            b.x += (p.x - b.x) * ease
            b.y += (p.y - b.y) * ease
            if t > tBow && t < tHome { b.y += CGFloat(sin(min(1, (t - tBow) / 1.2) * .pi)) * 10 }
            birds[i] = b
        }
        for k in sparks.indices { sparks[k].vy += 0.06; sparks[k].vx *= 0.985; sparks[k].x += sparks[k].vx; sparks[k].y += sparks[k].vy; sparks[k].life -= 0.016 }
        sparks.removeAll { $0.life <= 0 }
        for k in balloons.indices { balloons[k].y -= 1.6 }
        balloons.removeAll { $0.y < -60 }
        for k in confetti.indices { confetti[k].y += confetti[k].vy; confetti[k].x += confetti[k].vx + CGFloat(sin(t * 3 + confetti[k].s)) * 0.6 }
        for k in ribbons.indices { ribbons[k].y += 2.2 }
        return true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        ctx.setShouldAntialias(false)
        // Lights down, and up again at the end.
        let dark = min(1, t / 0.8) * (t > tHome ? max(0, 1 - (t - tHome) / 1.2) : 1)
        ctx.setFillColor(NSColor(calibratedRed: 0.04, green: 0.03, blue: 0.09, alpha: CGFloat(0.45 * dark)).cgColor)
        ctx.fill(bounds)
        // The disco ball, on its string, its tiles catching the light.
        let drop = CGFloat(min(1, t / 1.2) * (t > tHome ? max(0, 1 - (t - tHome) / 1.5) : 1))
        let bx = cx, by = -40 + drop * (H * 0.1 + 40), r: CGFloat = 22
        ctx.setFillColor(hexColor("#c9ccd6").cgColor)
        ctx.fill(CGRect(x: bx - 1, y: 0, width: 2, height: max(0, by - r)))
        var yy = -r
        while yy <= r {
            var xx = -r
            while xx <= r {
                if xx * xx + yy * yy <= r * r {
                    let lit = sin(Double(xx) * 0.4 + t * 6 + Double(yy) * 0.2) > 0.6
                    ctx.setFillColor((lit ? NSColor.white : (Int((xx + yy) / 6) % 2 != 0 ? hexColor("#9aa2b4") : hexColor("#c8d0dc"))).cgColor)
                    ctx.fill(CGRect(x: bx + xx - 3, y: by + yy - 3, width: 5, height: 5))
                }
                xx += 6
            }
            yy += 6
        }
        // Coloured beams, sweeping.
        if t > tRing && t < tHome {
            ctx.saveGState()
            ctx.setBlendMode(.plusLighter)
            ctx.setAlpha(CGFloat(min(1, (t - tRing) / 0.6)) * 0.14)
            let len = max(W, H) * 1.5
            for k in 0..<5 {
                let a = t * 0.8 + Double(k) * (.pi * 2 / 5)
                ctx.setFillColor(colors[k].cgColor)
                ctx.move(to: CGPoint(x: bx, y: by))
                ctx.addLine(to: CGPoint(x: bx + CGFloat(cos(a - 0.09)) * len, y: by + CGFloat(sin(a - 0.09)) * len))
                ctx.addLine(to: CGPoint(x: bx + CGFloat(cos(a + 0.09)) * len, y: by + CGFloat(sin(a + 0.09)) * len))
                ctx.closePath()
                ctx.fillPath()
            }
            ctx.restoreGState()
        }
        // Balloons, behind the birds.
        let ink = hexColor("#2a2433"), rows: [CGFloat] = [6, 10, 12, 14, 14, 14, 14, 12, 10, 8, 4]
        for s in balloons {
            let x = s.x0 + CGFloat(sin(t * 2 + s.sway)) * 8
            ctx.setFillColor(hexColor("#d9d4cc").cgColor); ctx.fill(CGRect(x: x - 0.5, y: s.y + 20, width: 1, height: 30))
            for (k, w) in rows.enumerated() { ctx.setFillColor(ink.cgColor); ctx.fill(CGRect(x: x - w - 2, y: s.y - 22 + CGFloat(k) * 4, width: (w + 2) * 2, height: 4)) }
            for (k, w) in rows.enumerated() { ctx.setFillColor(s.c.cgColor); ctx.fill(CGRect(x: x - w, y: s.y - 20 + CGFloat(k) * 4, width: w * 2, height: k == rows.count - 1 ? 2 : 4)) }
            ctx.setFillColor(NSColor.white.withAlphaComponent(0.6).cgColor); ctx.fill(CGRect(x: x - 8, y: s.y - 14, width: 4, height: 8))
        }
        // The birds: wings going, facing the way they fly.
        for b in birds where b.size > 0.01 && !b.frames.isEmpty {
            let w = 40 * 1.3 * b.size, h = 55 * 1.3 * b.size
            let flap = 1 - 0.14 * CGFloat(abs(sin(t * 14 + b.phase)))
            ctx.saveGState()
            ctx.translateBy(x: b.x, y: b.y)
            ctx.scaleBy(x: b.x - b.px < -0.2 ? -1 : 1, y: -flap)
            ctx.interpolationQuality = .none
            ctx.draw(b.frames[Int(t * 8 + Double(b.i)) % b.frames.count], in: CGRect(x: -w / 2, y: 0, width: w, height: h))
            ctx.restoreGState()
        }
        // Fireworks, confetti and ribbons in front.
        for s in sparks { ctx.setFillColor(s.c.withAlphaComponent(max(0, s.life)).cgColor); ctx.fill(CGRect(x: s.x - 2, y: s.y - 2, width: 4, height: 4)) }
        for c in confetti { ctx.setFillColor(c.c.cgColor); ctx.fill(CGRect(x: c.x, y: c.y, width: 5, height: 4)) }
        ctx.setShouldAntialias(true)
        ctx.setLineWidth(4)
        for rb in ribbons {
            ctx.setStrokeColor(rb.c.cgColor)
            for k in 0..<14 {
                let p = CGPoint(x: rb.x + CGFloat(sin(t * 5 + Double(k) * 0.6 + rb.ph)) * 10, y: rb.y - CGFloat(k) * 8)
                if k == 0 { ctx.move(to: p) } else { ctx.addLine(to: p) }
            }
            ctx.strokePath()
        }
    }
}
