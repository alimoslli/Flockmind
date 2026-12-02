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


// ---- The dance ----
// A real routine, every bird together on one beat: they line up, then step side to side, hop, flap their wings up,
// ripple a wave down the line, do a kick line, spin, and finish with one big jump, a freeze and a bow. On each beat
// one bird chirps, a different one each time, so the beat is a little tune. About 17 seconds.
final class Dance {
    private struct Dancer { let kind: String; let layer: CALayer; let fly: [CGImage]; let party: [CGImage]; let wings: [CGImage] }
    private struct Bit { let layer: CALayer; var x: CGFloat; var y: CGFloat; var vx: CGFloat; var vy: CGFloat; var spin: CGFloat }
    private let panel: NSPanel
    private let root = CALayer()
    private var dancers: [Dancer] = []
    private var confetti: [Bit] = []
    private var start = Date()
    private var door = CGPoint.zero
    private var clock: Timer?
    private var lastBeat = -1
    var isOn: Bool { clock != nil }
    var onChirp: ((String) -> Void)?

    /// One beat, in seconds; every move lasts four beats.
    private let beat = 0.5
    private enum Move: CaseIterable { case step, hop, wings, wave, kick, spin }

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
        panel.contentView = view
    }

    func play(kinds: [String], from doorOnScreen: CGPoint) {
        guard !isOn, let area = NSScreen.main?.frame else { return }
        panel.setFrame(area, display: false)
        root.frame = CGRect(origin: .zero, size: area.size)
        root.sublayers?.forEach { $0.removeFromSuperlayer() }
        door = CGPoint(x: doorOnScreen.x - area.minX, y: doorOnScreen.y - area.minY)
        dancers = kinds.map { kind in
            let layer = CALayer()
            layer.magnificationFilter = .nearest
            layer.bounds = CGRect(x: 0, y: 0, width: 40, height: 55)
            layer.anchorPoint = CGPoint(x: 0.5, y: 0)
            layer.isHidden = true
            root.addSublayer(layer)
            return Dancer(kind: kind, layer: layer, fly: Murmuration.frames(kind), party: Murmuration.frames(kind, mood: .done),
                          wings: Murmuration.frames(kind, mood: .needsYou))
        }
        confetti = []
        lastBeat = -1
        start = Date()
        panel.orderFrontRegardless()
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.step() }
        RunLoop.main.add(timer, forMode: .common)
        clock = timer
    }

    private func burstConfetti(at p: CGPoint) {
        let colors: [NSColor] = [.systemPink, .systemYellow, .systemTeal, .systemOrange, .systemPurple, .systemGreen]
        for k in 0..<80 {
            let layer = CALayer()
            layer.bounds = CGRect(x: 0, y: 0, width: 6, height: k % 3 == 0 ? 6 : 4)
            layer.backgroundColor = colors[k % colors.count].cgColor
            root.addSublayer(layer)
            confetti.append(Bit(layer: layer, x: p.x + CGFloat.random(in: -200...200), y: p.y, vx: CGFloat.random(in: -5...5), vy: CGFloat.random(in: 5...13), spin: CGFloat.random(in: -0.4...0.4)))
        }
    }

    private func step() {
        guard let area = NSScreen.main?.frame else { return }
        let t = Date().timeIntervalSince(start)
        let n = CGFloat(max(1, dancers.count))
        let spacing = min(60, (area.width - 140) / n)
        let left = (area.width - spacing * (n - 1)) / 2
        let floor: CGFloat = 70
        let enter = 2.0
        let moves = Move.allCases
        let routineEnd = enter + Double(moves.count) * 4 * beat
        let finale = routineEnd + 4 * beat           // the big jump, the freeze, the bow
        let home = finale + 1.6
        // The beat: one bird chirps on each beat, a different one each time.
        if t >= enter && t < finale {
            let b = Int((t - enter) / beat)
            if b != lastBeat { lastBeat = b; onChirp?(dancers[b % dancers.count].kind) }
        }
        if t >= routineEnd + 1.0 * beat && confetti.isEmpty { burstConfetti(at: CGPoint(x: area.width / 2, y: floor + 160)) }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for i in dancers.indices {
            let d = dancers[i]
            let fi = CGFloat(i)
            let lineX = left + fi * spacing
            var x = lineX, y = floor, scale: CGFloat = 1, faceLeft = false, tilt: CGFloat = 0, squash: CGFloat = 1
            var frames = d.party, frame = 0
            if t < enter {
                // Out of the door, quickly, into one straight line.
                let k = t - 0.04 * Double(i)
                if k < 0 { d.layer.isHidden = true; continue }
                let e = CGFloat(min(1, k / 1.2)), ease = e * e * (3 - 2 * e)
                x = door.x + (lineX - door.x) * ease
                y = door.y + (floor - door.y) * ease + sin(ease * .pi) * 80
                scale = min(1, CGFloat(k) * 5)
                faceLeft = lineX < door.x
                frames = d.fly; frame = Int(t * 8) % 2
            } else if t < routineEnd {
                // The routine: the same move for everyone, on the beat.
                let inRoutine = t - enter
                let move = moves[min(moves.count - 1, Int(inRoutine / (4 * beat)))]
                let b = inRoutine / beat                       // beats since the routine began
                let onBeat = CGFloat(abs(sin(b * .pi)))        // 0 on each beat, 1 halfway between
                switch move {
                case .step:
                    let side: CGFloat = Int(b) % 2 == 0 ? -1 : 1
                    x = lineX + side * 12 * (1 - onBeat * 0.3)
                    faceLeft = side < 0
                    squash = 1 - 0.08 * (1 - onBeat)
                case .hop:
                    y = floor + onBeat * 34
                    squash = onBeat < 0.2 ? 0.9 : 1
                case .wings:
                    frames = d.wings; frame = Int(b * 2) % 2
                    y = floor + onBeat * 10
                case .wave:
                    let w = (b * beat * 2).truncatingRemainder(dividingBy: 2.0) - Double(fi) / Double(n) * 1.6
                    y = floor + (w > 0 && w < 0.4 ? CGFloat(sin(w / 0.4 * .pi)) * 46 : 0)
                case .kick:
                    let mine = (Int(b) + i) % 2 == 0
                    y = floor + (mine ? onBeat * 40 : 0)
                    tilt = mine ? 0.25 * onBeat : 0
                case .spin:
                    faceLeft = Int(b * 4) % 2 == 0
                    y = floor + onBeat * 12
                }
            } else if t < finale {
                // The finale: one big jump together, a freeze at the top, then a bow.
                let f = (t - routineEnd) / beat
                if f < 1.5 { y = floor + CGFloat(sin(f / 1.5 * .pi / 2)) * 90; frames = d.wings }
                else if f < 2.5 { y = floor + 90 * CGFloat(1 - pow((f - 1.5) / 1.0, 2)); frames = d.wings }
                else { let bow = CGFloat(sin(min(1, (f - 2.5) / 1.5) * .pi)); tilt = 0.5 * bow; squash = 1 - 0.15 * bow }
            } else {
                // Home through the door.
                let e = CGFloat(min(1, max(0, (t - finale - Double(fi) * 0.03) / 1.2)))
                let ease = e * e * (3 - 2 * e)
                x = lineX + (door.x - lineX) * ease
                y = floor + (door.y - floor) * ease + sin(ease * .pi) * 80
                scale = max(0, 1 - max(0, ease - 0.7) / 0.3)
                faceLeft = door.x < lineX
                frames = d.fly; frame = Int(t * 8) % 2
            }
            d.layer.isHidden = scale <= 0.02
            d.layer.position = CGPoint(x: x, y: y)
            d.layer.contents = frames.isEmpty ? nil : frames[frame % frames.count]
            var transform = CATransform3DMakeScale(faceLeft ? -scale : scale, scale * squash, 1)
            transform = CATransform3DRotate(transform, faceLeft ? tilt : -tilt, 0, 0, 1)
            d.layer.transform = transform
        }
        for c in confetti.indices {
            confetti[c].vy -= 0.3
            confetti[c].vx *= 0.99
            confetti[c].x += confetti[c].vx
            confetti[c].y += confetti[c].vy
            confetti[c].layer.position = CGPoint(x: confetti[c].x, y: confetti[c].y)
            confetti[c].layer.setAffineTransform(CGAffineTransform(rotationAngle: CGFloat(t * 60) * confetti[c].spin))
        }
        CATransaction.commit()
        if t > home + Double(dancers.count) * 0.03 + 0.2 { stop() }
    }

    private func stop() {
        clock?.invalidate()
        clock = nil
        root.sublayers?.forEach { $0.removeFromSuperlayer() }
        dancers = []
        confetti = []
        panel.orderOut(nil)
    }
}
