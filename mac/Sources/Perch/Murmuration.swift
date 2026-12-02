import AppKit
import AVFoundation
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
// Ten seconds of party. The lights go down, a pixel disco ball drops and a neon FLOCK PARTY sign flickers on; every
// bird pops out of the home onto a light-up dance floor in a party hat; the secret Phoenix is the DJ, a size bigger,
// behind its booth; speakers thump on each side. Everyone dances on the same beat, a new move every four beats (bob,
// side-step, spin, jump), every other bird mirrored. Confetti on the last beats, a bow, lights up, and home.
// The music is one track made in code (kick, claps, hats and a chirp tune), started with the show so it stays in time.

final class Dance {
    private let panel: NSPanel
    private let view = PartyView()
    private var clock: Timer?
    private var player: AVAudioPlayer?
    var isOn: Bool { clock != nil }
    /// Play the party track (Settings › Sounds and fun).
    var sound = true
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
        view.start(kinds: kinds.filter { $0 != "phoenix" }, door: CGPoint(x: doorOnScreen.x - area.minX, y: area.maxY - doorOnScreen.y))
        panel.orderFrontRegardless()
        if sound, let data = PartyTrack.data, let p = try? AVAudioPlayer(data: data) {
            p.volume = 0.8
            p.prepareToPlay()
            p.play()
            player = p
        }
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
        player?.stop()
        player = nil
        panel.orderOut(nil)
    }
}

/// The party's music: made once, in code. 120 beats a minute, sixteen beats of dance after one second of lights down.
enum PartyTrack {
    static let beat = 0.5, from = 1.0, beats = 16
    static let data: Data? = make()

    private static func make() -> Data? {
        let rate = 22_050.0
        let length = Int((from + Double(beats) * beat + 0.4) * rate)
        var mix = [Double](repeating: 0, count: length)
        func add(at t: Double, seconds: Double, _ sample: (Double) -> Double) {
            let start = Int(t * rate), count = Int(seconds * rate)
            for i in 0..<count where start + i < length { mix[start + i] += sample(Double(i) / rate) }
        }
        var seed: UInt32 = 7
        func noise() -> Double { seed = seed &* 1_664_525 &+ 1_013_904_223; return Double(seed >> 8) / Double(1 << 24) * 2 - 1 }
        let tune = [0, 4, 7, 4, 9, 7, 4, 2]
        for b in 0..<beats {
            let t = from + Double(b) * beat
            // Kick on every beat: a falling thump.
            var phase = 0.0
            add(at: t, seconds: 0.2) { s in
                let f = 45 + 95 * exp(-s * 25)
                phase += 2 * .pi * f / rate
                return sin(phase) * 0.9 * exp(-s * 18)
            }
            // A hat between the beats, a clap on two and four.
            var last = 0.0
            add(at: t + beat / 2, seconds: 0.05) { s in let n = noise(); let hp = n - last; last = n; return hp * 0.12 * exp(-s * 70) }
            if b % 2 == 1 { add(at: t, seconds: 0.14) { s in noise() * 0.3 * exp(-s * 25) } }
            // A chirp on the off-beat, walking a happy tune.
            let f0 = 1_300 * pow(2, Double(tune[b % tune.count]) / 12)
            var cp = 0.0
            add(at: t + beat / 2, seconds: 0.13) { s in
                let f = s < 0.05 ? f0 * (1 + s / 0.05 * 0.5) : f0 * (1.5 - min(1, (s - 0.05) / 0.06) * 0.5)
                cp += 2 * .pi * f / rate
                let env = s < 0.01 ? s / 0.01 : exp(-(s - 0.01) * 30)
                return (abs(((cp / .pi).truncatingRemainder(dividingBy: 2)) - 1) * 2 - 1) * 0.25 * env
            }
        }
        var data = Data()
        func put32(_ v: UInt32) { var x = v.littleEndian; data.append(Data(bytes: &x, count: 4)) }
        func put16(_ v: UInt16) { var x = v.littleEndian; data.append(Data(bytes: &x, count: 2)) }
        data.append("RIFF".data(using: .ascii)!); put32(UInt32(36 + length * 2))
        data.append("WAVE".data(using: .ascii)!)
        data.append("fmt ".data(using: .ascii)!); put32(16); put16(1); put16(1); put32(UInt32(rate)); put32(UInt32(rate) * 2); put16(2); put16(16)
        data.append("data".data(using: .ascii)!); put32(UInt32(length * 2))
        for v in mix { put16(UInt16(bitPattern: Int16(max(-1, min(1, v * 0.6)) * 30_000))) }
        return data
    }
}

private final class PartyView: NSView {
    private struct Bird { let kind: String; let frame: CGImage?; let i: Int; var x: CGFloat; var y: CGFloat; var size: CGFloat = 0 }
    private struct Bit { var x, y, vy: CGFloat; let c: NSColor; let s: Double }
    private var birds: [Bird] = []
    private var confetti: [Bit] = []
    private var glints: [(a: Double, r: CGFloat, s: Double)] = []
    private var dj: CGImage?
    private var start = Date()
    private var door = CGPoint.zero
    private var t: Double = 0
    private let colors: [NSColor] = ["#ff5d8f", "#ffd23f", "#3ec9c1", "#ff8a3d", "#9b6dff", "#5cd67a", "#4fa3ff"].map { hexColor($0) }
    private let ink = hexColor("#2a2433")
    private var bow: Double { PartyTrack.from + Double(PartyTrack.beats) * PartyTrack.beat }
    private var end: Double { bow + 1.6 }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    private var W: CGFloat { bounds.width }
    private var H: CGFloat { bounds.height }

    func start(kinds: [String], door: CGPoint) {
        self.door = door
        birds = kinds.enumerated().map { i, kind in Bird(kind: kind, frame: Murmuration.frames(kind, mood: .done).first, i: i, x: door.x, y: door.y) }
        dj = Murmuration.frames("phoenix", mood: .done).first
        confetti = []
        glints = (0..<40).map { _ in (Double.random(in: 0...6.28), CGFloat.random(in: 0...1), Double.random(in: 0.3...0.8)) }
        start = Date()
    }

    /// The bird's place on the dance floor: two staggered rows along the bottom.
    private func spot(_ i: Int) -> CGPoint {
        let n = birds.count, front = i % 2 == 0, perRow = max(1, (n + 1) / 2), k = i / 2
        let span = min(W * 0.8, CGFloat(perRow) * 70)
        return CGPoint(x: W / 2 - span / 2 + (CGFloat(k) + (front ? 0.25 : 0.75)) * (span / CGFloat(perRow)), y: H - (front ? 70 : 125))
    }

    func step() -> Bool {
        t = Date().timeIntervalSince(start)
        if t > end { return false }
        let from = PartyTrack.from, beat = PartyTrack.beat
        for k in birds.indices {
            var b = birds[k]
            let s = spot(b.i)
            if t < from {
                let p = CGFloat(max(0, min(1, (t - Double(b.i) * 0.03) / 0.8))), e = p * p * (3 - 2 * p)
                b.x = door.x + (s.x - door.x) * e
                b.y = door.y + (s.y - door.y) * e - sin(e * .pi) * 90
                b.size = min(1, p * 3)
            } else if t < bow {
                b.x = s.x; b.y = s.y; b.size = 1
            } else {
                let p = CGFloat(max(0, min(1, (t - bow - 0.4 - Double(b.i) * 0.02) / 1.0))), e = p * p * (3 - 2 * p)
                b.x = s.x + (door.x - s.x) * e
                b.y = s.y + (door.y - s.y) * e - sin(e * .pi) * 90
                b.size = 1 - max(0, e - 0.7) / 0.3
            }
            birds[k] = b
        }
        // Confetti on the last beats.
        if t >= from + Double(PartyTrack.beats - 2) * beat && confetti.isEmpty {
            confetti = (0..<140).map { k in Bit(x: CGFloat.random(in: 0...W), y: -CGFloat.random(in: 0...(H * 0.4)), vy: CGFloat.random(in: 2...5), c: colors[k % colors.count], s: Double.random(in: 0...6)) }
        }
        for k in confetti.indices { confetti[k].y += confetti[k].vy }
        return true
    }

    private func image(_ ctx: CGContext, _ img: CGImage?, footX: CGFloat, footY: CGFloat, w: CGFloat, h: CGFloat, face: CGFloat = 1, squash: CGFloat = 1) {
        guard let img = img else { return }
        ctx.saveGState()
        ctx.translateBy(x: footX, y: footY)
        ctx.scaleBy(x: face, y: -squash)
        ctx.interpolationQuality = .none
        ctx.draw(img, in: CGRect(x: -w / 2, y: 0, width: w, height: h))
        ctx.restoreGState()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        ctx.setShouldAntialias(false)
        let from = PartyTrack.from, beat = PartyTrack.beat
        let lights = CGFloat(min(1, t / 0.6) * (t > bow ? max(0, 1 - (t - bow) / 1.2) : 1))
        let dancing = t >= from && t < bow
        let danceBeat = dancing ? Int((t - from) / beat) : -1
        let pulse = dancing ? CGFloat(1 - ((t - from) / beat).truncatingRemainder(dividingBy: 1)) : 0
        // Lights down.
        ctx.setFillColor(NSColor(calibratedRed: 0.04, green: 0.03, blue: 0.09, alpha: 0.5 * lights).cgColor)
        ctx.fill(bounds)
        // The disco ball.
        let bx = W / 2, by = -40 + lights * (H * 0.12 + 40), r: CGFloat = 24
        ctx.setFillColor(hexColor("#c9ccd6").withAlphaComponent(lights).cgColor)
        ctx.fill(CGRect(x: bx - 1, y: 0, width: 2, height: max(0, by - r)))
        var yy = -r
        while yy <= r {
            var xx = -r
            while xx <= r {
                if xx * xx + yy * yy <= r * r {
                    let lit = sin(Double(xx) * 0.4 + t * 6 + Double(yy) * 0.2) > 0.6
                    ctx.setFillColor((lit ? NSColor.white : (Int((xx + yy) / 6) % 2 != 0 ? hexColor("#9aa2b4") : hexColor("#c8d0dc"))).withAlphaComponent(lights).cgColor)
                    ctx.fill(CGRect(x: bx + xx - 3, y: by + yy - 3, width: 5, height: 5))
                }
                xx += 6
            }
            yy += 6
        }
        // Its beams.
        ctx.saveGState()
        ctx.setBlendMode(.plusLighter)
        ctx.setAlpha(0.15 * lights)
        let len = max(W, H) * 1.4
        for k in 0..<6 {
            let a = t * 0.9 + Double(k) * .pi / 3
            ctx.setFillColor(colors[k].cgColor)
            ctx.move(to: CGPoint(x: bx, y: by))
            ctx.addLine(to: CGPoint(x: bx + CGFloat(cos(a - 0.08)) * len, y: by + CGFloat(sin(a - 0.08)) * len))
            ctx.addLine(to: CGPoint(x: bx + CGFloat(cos(a + 0.08)) * len, y: by + CGFloat(sin(a + 0.08)) * len))
            ctx.closePath(); ctx.fillPath()
        }
        ctx.restoreGState()
        // Reflections of the ball, gliding over everything.
        ctx.setFillColor(NSColor.white.withAlphaComponent(0.7 * lights).cgColor)
        for g in glints {
            let a = g.a + t * g.s
            ctx.fill(CGRect(x: W / 2 + CGFloat(cos(a)) * W * 0.48 * g.r, y: H * 0.5 + CGFloat(sin(a * 1.3)) * H * 0.45 * g.r, width: 3, height: 3))
        }
        // The light-up dance floor.
        let fy = H - 150, fh: CGFloat = 120, tile: CGFloat = 36, fx0 = W * 0.1, fx1 = W * 0.9
        ctx.setFillColor(ink.withAlphaComponent(lights).cgColor)
        ctx.fill(CGRect(x: fx0 - 4, y: fy - 4, width: fx1 - fx0 + 8, height: fh + 8))
        var c = 0, x = fx0
        while x < fx1 {
            var rr = 0, y = fy
            while y < fy + fh {
                let on = (c + rr + max(0, danceBeat)) % 3 == 0
                let color = on ? colors[(c * 3 + rr + max(0, danceBeat)) % colors.count] : hexColor("#1c1730")
                ctx.setFillColor(color.withAlphaComponent((on ? 0.6 + 0.4 * pulse : 0.9) * lights).cgColor)
                ctx.fill(CGRect(x: x + 1, y: y + 1, width: tile - 2, height: tile / 2 - 2))
                y += tile / 2; rr += 1
            }
            x += tile; c += 1
        }
        // Speakers on both sides, thumping on the beat.
        ctx.setShouldAntialias(true)
        for side: CGFloat in [-1, 1] {
            let sx = W / 2 + side * min(W * 0.42, 560), sy = H - 40, bump = 1 + 0.08 * pulse
            ctx.setFillColor(ink.withAlphaComponent(lights).cgColor); ctx.fill(CGRect(x: sx - 30, y: sy - 110, width: 60, height: 110))
            ctx.setFillColor(hexColor("#3d3352").withAlphaComponent(lights).cgColor); ctx.fill(CGRect(x: sx - 26, y: sy - 106, width: 52, height: 102))
            for (cy, cr) in [(sy - 76, CGFloat(18)), (sy - 30, CGFloat(12))] {
                ctx.setFillColor(hexColor("#15111f").withAlphaComponent(lights).cgColor); ctx.fillEllipse(in: CGRect(x: sx - cr * bump, y: cy - cr * bump, width: cr * 2 * bump, height: cr * 2 * bump))
                ctx.setFillColor(hexColor("#6c7586").withAlphaComponent(lights).cgColor); ctx.fillEllipse(in: CGRect(x: sx - cr * 0.4 * bump, y: cy - cr * 0.4 * bump, width: cr * 0.8 * bump, height: cr * 0.8 * bump))
            }
        }
        // The DJ: the secret Phoenix, a size bigger, behind its booth.
        let djX = W / 2, djY = H - 245
        if lights > 0.05 {
            ctx.setAlpha(lights)
            let hop = dancing ? CGFloat(abs(sin(t * .pi * 4))) * 7 : 0
            image(ctx, dj, footX: djX, footY: djY + 4 - hop, w: 80, h: 110)
            ctx.setFillColor(ink.cgColor); ctx.fill(CGRect(x: djX - 70, y: djY - 14, width: 140, height: 44))
            ctx.setFillColor(hexColor("#5b3fa0").cgColor); ctx.fill(CGRect(x: djX - 66, y: djY - 10, width: 132, height: 36))
            ctx.setFillColor(hexColor("#15111f").cgColor); ctx.fillEllipse(in: CGRect(x: djX - 48, y: djY - 12, width: 28, height: 28))
            ctx.setStrokeColor(hexColor("#ffd23f").cgColor); ctx.setLineWidth(2)
            ctx.addArc(center: CGPoint(x: djX - 34, y: djY + 2), radius: 8, startAngle: CGFloat(t * 12), endAngle: CGFloat(t * 12 + 1.2), clockwise: false); ctx.strokePath()
            for k in 0..<5 { ctx.setFillColor(colors[(k + max(0, danceBeat)) % colors.count].cgColor); ctx.fill(CGRect(x: djX - 6 + CGFloat(k) * 12, y: djY - 2, width: 8, height: 8)) }
            // The old Boombox home, on the floor beside the booth, thumping along.
            ctx.setShouldAntialias(false)
            drawBoombox(ctx, x: djX + 80, y: djY + 30 - 66, pulse: pulse, on: dancing, t: t * 1000)
            ctx.setShouldAntialias(true)
            ctx.setAlpha(1)
        }
        // The neon sign, flickering on.
        if t > 0.7 && lights > 0.05 {
            let flick: CGFloat = t < 1.3 ? (Int(t * 20) % 3 != 0 ? 1 : 0.2) : 1
            let words = NSAttributedString(string: "FLOCK PARTY", attributes: [.font: NSFont.systemFont(ofSize: 34, weight: .heavy), .foregroundColor: hexColor("#ffd6e4").withAlphaComponent(lights * flick)])
            ctx.saveGState()
            ctx.setShadow(offset: .zero, blur: 18, color: hexColor("#ff5d8f").withAlphaComponent(lights * flick).cgColor)
            let size = words.size()
            words.draw(at: CGPoint(x: W / 2 - size.width / 2, y: H * 0.12 + 46))
            ctx.restoreGState()
        }
        // The dancers, in party hats.
        ctx.setShouldAntialias(false)
        for b in birds where b.size > 0.02 {
            let s = spot(b.i)
            var footX = b.x, footY = b.y, face: CGFloat = 1, squash: CGFloat = 1
            if dancing {
                let bt = (t - from) / beat, n = Int(bt), f = bt - Double(n), move = (n / 4) % 4
                let mirror: CGFloat = b.i % 2 == 1 ? -1 : 1, on = CGFloat(sin(f * .pi))
                var hop: CGFloat = 0
                switch move {
                case 0: hop = on * 10; squash = f < 0.15 ? 0.88 : 1; face = mirror
                case 1: footX = s.x + (n % 2 == 1 ? 14 : -14) * mirror; face = (n % 2 == 1 ? 1 : -1) * mirror; hop = on * 4
                case 2: face = Int(f * 4) % 2 == 1 ? -1 : 1; hop = on * 12
                default: hop = n % 2 == 0 ? on * 40 : on * 8; squash = f < 0.12 ? 0.85 : 1; face = mirror
                }
                footY = s.y - hop
            } else if t >= bow && t - bow < 0.4 {
                squash = 1 - 0.15 * CGFloat(sin((t - bow) / 0.4 * .pi))
            } else if t >= bow {
                face = door.x < s.x ? -1 : 1
            }
            let w = 40 * 1.3 * b.size, h = 55 * 1.3 * b.size
            image(ctx, b.frame, footX: footX, footY: footY, w: w, h: h, face: face, squash: squash)
            if t < bow + 0.4 {
                // A party hat: a striped cone with a pom-pom.
                let hc = colors[b.i % colors.count], top = footY - h * squash + 8 * b.size
                for k in 0..<5 {
                    ctx.setFillColor((k % 2 == 1 ? NSColor.white : hc).cgColor)
                    ctx.fill(CGRect(x: footX - CGFloat(5 - k) * 1.6, y: top - CGFloat(k) * 3, width: CGFloat(5 - k) * 3.2, height: 3))
                }
                ctx.setFillColor(hexColor("#ffd23f").cgColor); ctx.fill(CGRect(x: footX - 2, y: top - 18, width: 4, height: 4))
            }
        }
        for bit in confetti {
            ctx.setFillColor(bit.c.cgColor)
            ctx.fill(CGRect(x: bit.x + CGFloat(sin(t * 3 + bit.s)) * 6, y: bit.y, width: 5, height: 4))
        }
    }
}
