import AppKit

// The flock: pixel birds, 16 x 20 cells, facing you.
// Every bird can do every behaviour; the kind is only the look.

/// What the bird is doing. It picks the animation.
enum Mood {
    case idle, onIt, thinking, working, longWait, needsYou, egg, failed, done, waiting, asleep
    case peck, hum, playCatch, stretch
    /// Out of juice (the usage limit): on its back with its feet up, X's for eyes and its tongue out.
    case knockedOut
}

struct Species {
    let name: String
    let call: String
    let eyes: [[Int]]
    let eyeArea: [Int]
    let eyeColor: NSColor
    let hasPupil: Bool
    let beakX: Int, beakY: Int, beakW: Int, beakH: Int
    let lid: Character
    let wing: Character
    let wingY: Int
    let legY: Int
    let palette: [Character: NSColor]
    let grid: [[Character]]
    /// The rare bird (Vesper): it hatches from your 100th finished task and is never given out by itself.
    let rare: Bool
    /// A bird drawn by hand at the finer size (32 x 40 half-cells), used as it is instead of the doubled grid.
    let fine: [[Character]]?
    /// For a bird drawn at the finer size, in half-cells: each eye's box [x, y, w, h], the mouth's box, and the crown
    /// tips that catch the light.
    let fineEyes: [[Int]]
    let fineMouth: [Int]?
    let twinkle: [[Int]]
    /// It never flaps (its wings stay folded).
    let noWings: Bool
}

let inkColor = hexColor("#1d1b22")
let outlineColor = hexColor("#2a2433")

func hexColor(_ hex: String) -> NSColor {
    var text = hex
    if text.hasPrefix("#") { text.removeFirst() }
    let value = UInt32(text, radix: 16) ?? 0
    return NSColor(
        srgbRed: CGFloat((value >> 16) & 0xff) / 255,
        green: CGFloat((value >> 8) & 0xff) / 255,
        blue: CGFloat(value & 0xff) / 255,
        alpha: 1)
}

/// Every kind of bird, read once from the list the web app also uses.
let allSpecies: [String: Species] = {
    var out: [String: Species] = [:]
    guard let data = speciesJSON.data(using: .utf8),
          let top = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return out }
    for (kind, raw) in top {
        guard let s = raw as? [String: Any],
              let rows = s["grid"] as? [String],
              let pal = s["pal"] as? [String: String],
              let beak = s["beak"] as? [String: Any] else { continue }
        var palette: [Character: NSColor] = [:]
        for (key, hex) in pal { if let ch = key.first { palette[ch] = hexColor(hex) } }
        let number: (Any?) -> Int = { ($0 as? NSNumber)?.intValue ?? 0 }
        let eyes = (s["eyes"] as? [[Any]] ?? []).map { pair in pair.map { number($0) } }
        let area = (s["eyeArea"] as? [Any])?.map { number($0) } ?? [0, 0, 2, 2]
        out[kind] = Species(
            name: s["name"] as? String ?? kind,
            call: s["call"] as? String ?? "HEY!",
            eyes: eyes,
            eyeArea: area.count == 4 ? area : [0, 0, 2, 2],
            eyeColor: (s["eyeCol"] as? String).map(hexColor) ?? inkColor,
            hasPupil: (s["pupil"] as? Bool) ?? false,
            beakX: number(beak["x"]), beakY: number(beak["y"]), beakW: number(beak["w"]), beakH: number(beak["h"]),
            lid: (s["lid"] as? String)?.first ?? "w",
            wing: (s["wing"] as? String)?.first ?? "s",
            wingY: number(s["wingY"]),
            legY: number(s["legY"]),
            palette: palette,
            grid: rows.map { Array($0) },
            rare: (s["rare"] as? Bool) ?? false,
            fine: (s["fine"] as? [String])?.map { Array($0) },
            fineEyes: (s["fineEyes"] as? [[Any]] ?? []).map { box in box.map { number($0) } },
            fineMouth: (s["fineMouth"] as? [Any])?.map { number($0) },
            twinkle: (s["twinkle"] as? [[Any]] ?? []).map { pt in pt.map { number($0) } },
            noWings: (s["noWings"] as? Bool) ?? false)
    }
    return out
}()

func species(_ kind: String) -> Species? { allSpecies[kind] ?? allSpecies["chicken"] }

/// How a bird moves in each mood, one step a tick (about six a second), in cells: the whole bird (`x`, `y`; up is
/// negative) and how far its body sinks over its feet (`bob`). Big enough to see on the deck, where a cell is two
/// points: a hop is two cells, with a crouch before it. Kept the same as MOTION in birds.js.
func birdMotion(_ mood: Mood, tick: Int) -> (x: Int, y: Int, bob: Int) {
    let t = max(tick, 0)
    func at(_ steps: [Int]) -> Int { steps[t % steps.count] }
    switch mood {
    case .onIt: return (0, at([0, -2, -2, 0]), at([1, 0, 0, 0]))
    case .needsYou: return (0, at([0, -1, -2, -2, -1, 0]), at([1, 0, 0, 0, 0, 0]))
    case .done: return (0, at([0, -2, -2, 0, 0, 0]), at([1, 0, 0, 1, 0, 0]))
    case .failed: return (at([0, -1, 0, 1]), 0, 0)
    case .hum: return (at([0, 1, 2, 1, 0, -1, -2, -1]), 0, 0)
    case .stretch: return (0, [0, -1, -1, 0][(t / 3) % 4], 0)
    case .waiting: return (at([0, -1, 0, -1, 0, 0, 0, 0]), 0, 0)
    case .working: return (0, 0, at([0, 1, 0, 1, 0, 0, 0, 0]))
    case .thinking: return (0, 0, (t / 6) % 2)
    case .asleep: return (0, 0, (t / 8) % 2)
    case .egg: return (0, 0, t % 12 == 0 ? 1 : 0)
    case .peck: return (0, 0, at([0, 2, 2, 0, 2, 2, 0, 0, 0, 0]))
    case .playCatch: return (0, 0, t % 9 == 7 ? 1 : 0)
    default: return (0, 0, 0)
    }
}

/// The top row of a bird's drawing, so signs float just over its head.
func birdTop(_ s: Species) -> Int {
    if let fine = s.fine, let row = fine.firstIndex(where: { $0.contains { $0 != "." } }) { return row / 2 }
    return max(0, s.grid.firstIndex(where: { $0.contains { $0 != "." } }) ?? 0)
}

// Signs over a bird, as in birds.js: a thought cloud, a Z, a note, a "!" and a spark.
private let signCloud = [".#######.", "#########", "#########", ".#######."]
private let signZ = ["#####", "...#.", "..#..", ".#...", "#####"]
private let signNote = ["..#", "..#", "###", "###"]
private let signBang = ["##", "##", "##", "##", "##", "..", "##", "##"]
private let signSpark = [".#.", "###", ".#."]

/// A sign over a bird: "#" in its colour with ink around it, so it shows on any desktop, light or dark. A solid sign
/// gets a rounded outline; an open one (a Z, a note, a spark) sits on a little ink tile, so its shape still reads on a
/// light desktop. Drawn the right way round even when the bird faces the other way.
private func drawSign(_ p: Painter, _ rows: [String], x: Int, y: Int, _ fill: NSColor, open: Bool = false, mirrored: Bool) {
    let grid = rows.map { mirrored ? Array($0.reversed()) : Array($0) }
    let width = grid.map { $0.count }.max() ?? 0
    func at(_ i: Int, _ j: Int) -> Bool { j >= 0 && j < grid.count && i >= 0 && i < grid[j].count && grid[j][i] == "#" }
    for j in -1...grid.count {
        for i in -1...width {
            if at(i, j) { p.cell(x + i, y + j, 1, 1, fill) }
            else if at(i - 1, j) || at(i + 1, j) || at(i, j - 1) || at(i, j + 1) { p.cell(x + i, y + j, 1, 1, outlineColor) }
            else if open && (at(i - 1, j - 1) || at(i + 1, j - 1) || at(i - 1, j + 1) || at(i + 1, j + 1)) { p.cell(x + i, y + j, 1, 1, outlineColor) }
        }
    }
}

// The little scene the bird lives in, in cells: the bird on the left, helpers and eggs to its right.
let sceneWidth = 100
let sceneHeight = 30
private let birdX = 5
private let birdY = 8

private let eggRows = [".kkk.", "kwwwk", "kwwwk", "kwwsk", "kwssk", ".kkk."].map { Array($0) }
/// Eggs on the finer grid: a lit cap and a shaded side, 10 x 11 half-cells.
private let fineEggRows = ["...kkkk...", "..kwhwwk..", ".kwhhwwwk.", ".kwhwwwwk.", "kwwwwwwwwk", "kwwwwwwwsk", "kwwwwwwwsk", "kwwwwwwssk", "kwwwwwsssk", ".kwwwssssk", "..kkkkkkk."].map { Array($0) }
private let fineEggPalette: [Character: NSColor] = ["k": outlineColor, "w": hexColor("#fbf1dc"), "h": .white, "s": hexColor("#e2d3b1")]

/// Draws one egg at (x, y) in cells, on the finer grid.
func drawEgg(_ p: Painter, x: CGFloat, y: CGFloat) {
    for (j, row) in fineEggRows.enumerated() {
        for (i, ch) in row.enumerated() where ch != "." {
            p.dot(x + CGFloat(i) / 2, y + CGFloat(j) / 2, 0.5, 0.5, fineEggPalette[ch] ?? outlineColor)
        }
    }
}
private let eggPalette: [Character: NSColor] = ["k": outlineColor, "w": hexColor("#fbf1dc"), "s": hexColor("#e2d3b1")]

/// Draws with one cell as `unit` points, in a space whose y grows downward.
struct Painter {
    let ctx: CGContext
    let unit: CGFloat
    var dx: CGFloat = 0
    var dy: CGFloat = 0
    var scale: CGFloat = 1

    func cell(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ color: NSColor) {
        ctx.setFillColor(color.cgColor)
        let u = unit * scale
        ctx.fill(CGRect(x: (dx + CGFloat(x) * scale) * unit, y: (dy + CGFloat(y) * scale) * unit, width: CGFloat(w) * u, height: CGFloat(h) * u))
    }

    /// Like `cell`, for the half-cells of the finer drawing.
    func dot(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: NSColor) {
        ctx.setFillColor(color.cgColor)
        let u = unit * scale
        ctx.fill(CGRect(x: (dx + x * scale) * unit, y: (dy + y * scale) * unit, width: w * u, height: h * u))
    }

    func moved(_ x: CGFloat, _ y: CGFloat, scale by: CGFloat = 1) -> Painter {
        var next = self
        next.dx += x * scale
        next.dy += y * scale
        next.scale *= by
        return next
    }

    func rows(_ rows: [[Character]], _ palette: [Character: NSColor], at x: Int, _ y: Int) {
        for (j, row) in rows.enumerated() {
            for (i, ch) in row.enumerated() where ch != "." {
                cell(x + i, y + j, 1, 1, palette[ch] ?? inkColor)
            }
        }
    }
}

/// A color made lighter (amount > 0) or darker (amount < 0).
func toned(_ color: NSColor, _ amount: CGFloat) -> NSColor {
    guard let c = color.usingColorSpace(.sRGB) else { return color }
    let f: (CGFloat) -> CGFloat = { v in amount >= 0 ? v + (1 - v) * amount : v * (1 + amount) }
    return NSColor(srgbRed: f(c.redComponent), green: f(c.greenComponent), blue: f(c.blueComponent), alpha: 1)
}

/// Each bird drawn at twice its grid: Scale2x rounds the stair-step edges, then a light rim on top edges and a soft
/// shade on bottom edges add detail. Faces and moods still use the 16 x 20 grid. Made once per bird.
private var fineGrids: [String: [[NSColor?]]] = [:]
private func fineGrid(_ s: Species) -> [[NSColor?]] {
    if let known = fineGrids[s.name] { return known }
    // A bird drawn by hand at the finer size is used as it is: its light and shade are already drawn in.
    if let own = s.fine {
        let colors = own.map { row in row.map { ch -> NSColor? in ch == "." ? nil : (s.palette[ch] ?? inkColor) } }
        fineGrids[s.name] = colors
        return colors
    }
    let at: (Int, Int) -> Character = { x, y in
        guard y >= 0, y < s.grid.count, x >= 0, x < s.grid[y].count else { return "." }
        return s.grid[y][x]
    }
    var chars: [[Character]] = []
    for y in 0..<20 {
        var top: [Character] = [], bottom: [Character] = []
        for x in 0..<16 {
            let P = at(x, y), A = at(x, y - 1), B = at(x + 1, y), C = at(x - 1, y), D = at(x, y + 1)
            top.append(C == A && C != D && A != B ? A : P)
            top.append(A == B && A != C && B != D ? B : P)
            bottom.append(D == C && D != B && C != A ? C : P)
            bottom.append(B == D && B != A && D != C ? D : P)
        }
        chars.append(top)
        chars.append(bottom)
    }
    var colors: [[NSColor?]] = []
    for (y, row) in chars.enumerated() {
        var line: [NSColor?] = []
        for (x, ch) in row.enumerated() {
            if ch == "." { line.append(nil); continue }
            let base = s.palette[ch] ?? inkColor
            if ch == "k" { line.append(base); continue }
            let up: Character = y > 0 ? chars[y - 1][x] : "."
            let down: Character = y + 1 < chars.count ? chars[y + 1][x] : "."
            if up == "k" || up == "." { line.append(toned(base, 0.28)) }
            else if down == "k" || down == "." { line.append(toned(base, -0.14)) }
            else { line.append(base) }
        }
        colors.append(line)
    }
    fineGrids[s.name] = colors
    return colors
}

private func drawBody(_ p: Painter, _ s: Species, rows range: Range<Int>, skipRightLeg: Bool = false) {
    let grid = fineGrid(s)
    for y in (range.lowerBound * 2)..<min(range.upperBound * 2, grid.count) {
        var x = 0
        while x < 32 {
            guard let color = grid[y][x], !(skipRightLeg && x >= 16) else { x += 1; continue }
            var w = 1
            while x + w < 32, let next = grid[y][x + w], next == color, !(skipRightLeg && x + w >= 16) { w += 1 }
            p.dot(CGFloat(x) / 2, CGFloat(y) / 2, CGFloat(w) / 2, 0.5, color)
            x += w
        }
    }
}

private enum EyeLook { case open, closed, happy }

private func drawEyes(_ p: Painter, _ s: Species, _ look: EyeLook, glance: Int) {
    // Eyes given in half-cells (a bird drawn at the finer size): the same looks, at that size.
    if !s.fineEyes.isEmpty {
        for box in s.fineEyes where box.count >= 4 {
            let x = CGFloat(box[0]) / 2, y = CGFloat(box[1]) / 2, w = CGFloat(box[2]) / 2, h = CGFloat(box[3]) / 2
            switch look {
            case .open:
                p.dot(x, y, w, h, s.eyeColor)
                p.dot(x + (glance == 1 ? w - 0.5 : 0), y + (glance == 2 ? 0.5 : 0), 0.5, 0.5, .white)
            case .closed, .happy:
                p.dot(x, y, w, h, s.palette[s.lid] ?? .white)
                p.dot(x, look == .happy ? y : y + h - 0.5, w, 0.5, inkColor)
            }
        }
        return
    }
    for (i, eye) in s.eyes.enumerated() where eye.count >= 2 {
        let ex = eye[0], ey = eye[1]
        switch look {
        case .open:
            p.cell(ex, ey, 2, 2, s.eyeColor)
            if s.hasPupil {
                p.cell(ex + (i == 0 ? 1 : 0), ey + 1, 1, 1, inkColor)
            } else {
                p.cell(ex + (glance == 1 ? 1 : 0), ey + (glance == 2 ? 1 : 0), 1, 1, .white)
            }
        case .closed, .happy:
            let a = s.eyeArea
            p.cell(ex + a[0], ey + a[1], a[2], a[3], s.palette[s.lid] ?? .white)
            p.cell(ex + a[0], look == .happy ? ey : ey + 1, a[2], 1, inkColor)
        }
    }
}

private func drawWings(_ p: Painter, _ s: Species, up: Bool) {
    if s.noWings { return }
    let color = s.palette[s.wing] ?? hexColor("#7d8797")
    let cells: [(Int, Int)] = up ? [(-1, 0), (-2, -1), (-2, 0), (-3, -2), (-3, -1)] : [(-1, 0), (-2, 0), (-3, 1), (-2, 1)]
    for (x, y) in cells {
        p.cell(x, s.wingY + y, 1, 1, color)
        p.cell(15 - x, s.wingY + y, 1, 1, color)
    }
}

/// The bird in its scene. `tick` moves on about seven times a second.
/// `eggs` are finished tasks (up to four drawn). `helpers` are side jobs out right now, each a small copy of the bird.
/// `friends` are other chats shown beside it on the branch; the first `needy` of them need you and wave a flag.
/// `signs` (a thought, a Z, a note over its head) are left out while the bird holds up a label there.
func drawScene(_ ctx: CGContext, unit: CGFloat, kind: String, mood: Mood, tick: Int, eggs: Int, helpers: Int, friends: [String] = [], needy: Int = 0, signs: Bool = true) {
    guard let s = species(kind) else { return }
    // Knocked out: the whole bird turned over, so it lies on its back on the perch with its feet in the air.
    let out = mood == .knockedOut
    if out {
        ctx.saveGState()
        let cx = CGFloat(birdX + 8) * unit, cy = CGFloat(birdY + 10) * unit
        ctx.translateBy(x: cx, y: cy); ctx.rotate(by: .pi); ctx.translateBy(x: -cx, y: -cy)
    }
    defer { if out { ctx.restoreGState() } }
    let scene = Painter(ctx: ctx, unit: unit)
    let orange = hexColor("#e8922a")

    // How the whole bird moves, and how its body bobs over its feet (the same steps as the web drawing).
    let t = max(tick, 0)
    let motion = birdMotion(mood, tick: t)
    let hopX = motion.x, hopY = motion.y, bob = motion.bob
    // The deck mirrors the whole scene when the home is on the left; signs are turned back so they still read.
    let mirrored = ctx.ctm.a < 0

    let bird = scene.moved(CGFloat(birdX + hopX), CGFloat(birdY + hopY))
    let tapping = mood == .waiting
    let tucked = mood == .longWait
    drawBody(bird, s, rows: s.legY..<20, skipRightLeg: tapping || tucked)
    if tapping, s.fine != nil {
        // The right foot taps, lifted from the finer drawing.
        let lifted = bird.moved(0, CGFloat([0, -1, 0, -1, 0, 0, 0, 0][t % 8]))
        let grid = fineGrid(s)
        for y in (s.legY * 2)..<grid.count {
            for x in 16..<min(32, grid[y].count) { if let color = grid[y][x] { lifted.dot(CGFloat(x) / 2, CGFloat(y) / 2, 0.5, 0.5, color) } }
        }
    } else if tapping {
        let lifted = bird.moved(0, CGFloat([0, -1, 0, -1, 0, 0, 0, 0][t % 8]))
        for y in s.legY..<20 where y < s.grid.count {
            for (x, ch) in s.grid[y].enumerated() where ch != "." && x >= 8 { lifted.cell(x, y, 1, 1, s.palette[ch] ?? inkColor) }
        }
    }

    let body = bird.moved(0, CGFloat(bob))
    drawBody(body, s, rows: 0..<s.legY)

    let happyMoods: [Mood] = [.egg, .done, .onIt, .hum, .stretch]
    let happy = happyMoods.contains(mood)
    let sleepy = mood == .asleep || mood == .longWait
    let glance = (mood == .working || mood == .peck) ? 2 : (mood == .thinking ? 1 : 0)
    if happy { drawEyes(body, s, .happy, glance: glance) }
    else if sleepy { drawEyes(body, s, .closed, glance: glance) }
    else { drawEyes(body, s, tick % 24 == 23 ? .closed : .open, glance: glance) }

    if out {
        // X's for eyes, and the tongue hanging out of its beak.
        let lid = s.palette[s.lid] ?? .white
        for box in s.fineEyes where box.count >= 4 {
            // At the finer size: the eye shut tight, a line across it.
            let x = CGFloat(box[0]) / 2, y = CGFloat(box[1]) / 2, w = CGFloat(box[2]) / 2, h = CGFloat(box[3]) / 2
            body.dot(x, y, w, h, lid)
            body.dot(x - 0.5, y + h / 2 - 0.25, w + 1, 0.5, inkColor)
        }
        for eye in s.eyes where eye.count >= 2 && s.fineEyes.isEmpty {
            let ex = CGFloat(eye[0]), ey = CGFloat(eye[1])
            body.cell(eye[0], eye[1], 2, 2, lid)
            for k in 0..<4 {
                let d = CGFloat(k) * 0.5
                body.dot(ex + d, ey + d, 0.5, 0.5, inkColor)
                body.dot(ex + 1.5 - d, ey + d, 0.5, 0.5, inkColor)
            }
        }
        let tongue = hexColor("#ff7a9a")
        if let m = s.fineMouth, m.count >= 4 {
            let tx = CGFloat(m[0]) / 2, ty = CGFloat(m[1] + m[3]) / 2
            body.dot(tx, ty, CGFloat(m[2]) / 2, 1, tongue)
            body.dot(tx, ty + 1, CGFloat(m[2]) / 2, 0.5, hexColor("#d94f72"))
        } else {
            body.dot(CGFloat(s.beakX) + CGFloat(s.beakW) / 2 - 0.5, CGFloat(s.beakY + s.beakH), 1, 1.5, tongue)
            body.dot(CGFloat(s.beakX) + CGFloat(s.beakW) / 2 - 0.5, CGFloat(s.beakY + s.beakH) + 1.5, 1, 0.5, hexColor("#d94f72"))
        }
    }
    if mood == .needsYou || mood == .onIt { drawWings(body, s, up: tick % 2 == 0) }
    if mood == .stretch && (tick / 3) % 4 != 0 && (tick / 3) % 4 != 3 { drawWings(body, s, up: true) }
    if (mood == .needsYou || mood == .done) && tick % 4 < 2 {
        if let m = s.fineMouth, m.count >= 4 {
            body.dot(CGFloat(m[0]) / 2, CGFloat(m[1]) / 2, CGFloat(m[2]) / 2, CGFloat(m[3]) / 2, hexColor("#6b1f2a"))
        } else {
            let last = s.beakY + s.beakH - 1
            body.cell(s.beakX, last, s.beakW, 1, hexColor("#6b1f2a"))
        }
    }

    // Small things in front of the bird and on the perch (the same as the web drawing).
    switch mood {
    case .working:
        scene.cell(birdX + 2, 21, 12, 6, hexColor("#8b93a1"))
        scene.cell(birdX + 3, 22, 10, 4, hexColor("#d5dae2"))
        scene.cell(birdX + 7, 23, 2, 2, t % 6 < 3 ? hexColor("#f2b630") : .white)
        scene.cell(birdX + 1, 27, 14, 1, hexColor("#6d7584"))
        // A spark off the keys at every nod, left then right.
        if t % 8 == 1 { drawSign(scene, signSpark, x: birdX - 1, y: 19, hexColor("#ffd23f"), open: true, mirrored: mirrored) }
        if t % 8 == 3 { drawSign(scene, signSpark, x: birdX + 14, y: 19, hexColor("#ffd23f"), open: true, mirrored: mirrored) }
    case .longWait:
        drawSign(scene, ["#", "#"], x: birdX + 13, y: birdY + 3 + (t * 2 / 3) % 6, hexColor("#7cc4ff"), mirrored: mirrored)
    case .waiting:
        // Where its foot taps the perch.
        if t % 8 == 2 || t % 8 == 4 {
            scene.cell(birdX + 13, 27, 1, 1, outlineColor)
            scene.cell(birdX + 15, 26, 1, 1, outlineColor)
        }
    case .peck:
        let crumb = hexColor("#b98a4e"), jump = [0, 0, -1, 0, 0, -1, 0, 0, 0, 0][t % 10]
        scene.cell(birdX + 7, 27, 1, 1, crumb)
        scene.cell(birdX + 4, 27 + jump, 1, 1, crumb)
        scene.cell(birdX + 10, 27 + jump, 1, 1, crumb)
    case .playCatch:
        let height = [0, 2, 4, 5, 4, 2, 0, 0, 0][t % 9]
        scene.cell(birdX + 7, birdY - 2 - height, 2, 2, orange)
    case .failed:
        scene.cell(2, 25, 1, 1, hexColor("#6b4a2b")); scene.cell(1, 26, 3, 1, hexColor("#6b4a2b")); scene.cell(0, 27, 5, 1, hexColor("#6b4a2b"))
    default: break
    }

    // Signs over its head, which go where it goes: a thought, a Z, a note, a "!".
    if signs {
        let top = birdTop(s)
        switch mood {
        case .thinking:
            // A thought rises from its head: a dot, a bigger dot, then a cloud that fills with dots.
            let phase = t % 18
            drawSign(bird, ["#"], x: 12, y: top - 2, .white, mirrored: mirrored)
            if phase >= 3 { drawSign(bird, ["##", "##"], x: 13, y: top - 6, .white, mirrored: mirrored) }
            if phase >= 6 {
                drawSign(bird, signCloud, x: 4, y: top - 11, .white, mirrored: mirrored)
                for k in 0..<3 where phase >= 8 + k * 2 { bird.cell(mirrored ? 10 - k * 2 : 6 + k * 2, top - 9, 1, 1, outlineColor) }
            }
        case .asleep:
            // One Z at a time drifts up and away from its head.
            let path = [(0, 0), (0, 0), (0, 0), (1, -1), (1, -1), (1, -1), (1, -2), (1, -2), (1, -2), (2, -3), (2, -3), (2, -3)]
            let i = t % path.count
            if i < path.count - 1 { drawSign(bird, signZ, x: 11 + path[i].0, y: top - 7 + path[i].1, hexColor("#9cc9ff"), open: true, mirrored: mirrored) }
        case .hum, .done:
            let i = t % 8
            if i < 7 { drawSign(bird, signNote, x: 12, y: top - 6 - i / 2, hexColor("#ffb347"), open: true, mirrored: mirrored) }
        case .needsYou:
            if t % 6 < 4 { drawSign(bird, signBang, x: 14, y: top - 9, hexColor("#ff9a3c"), mirrored: mirrored) }
        default: break
        }
    }

    // Helpers out on a side job: each one a small copy of this bird (up to four).
    let kids = min(max(helpers, 0), 4)
    for i in 0..<kids {
        let lift: CGFloat = (tick / 2 + i) % 4 == 1 ? -1 : 0
        let small = scene.moved(CGFloat(23 + i * 9), 18 + lift, scale: 0.5)
        drawBody(small, s, rows: 0..<20)
        drawEyes(small, s, .open, glance: 0)
    }

    // Other agents that are busy right now: small birds of their own kind, further along.
    var friendX = kids > 0 ? 24 + kids * 9 : 24
    for (i, friendKind) in friends.prefix(3).enumerated() {
        guard let friend = species(friendKind) else { continue }
        let lift: CGFloat = (tick / 3 + i) % 5 == 1 ? -1 : 0
        let small = scene.moved(CGFloat(friendX), 18 + lift, scale: 0.5)
        drawBody(small, friend, rows: 0..<20)
        drawEyes(small, friend, .open, glance: 2)
        // A chat that needs you: an orange "!" over its head, blinking.
        if i < needy && tick % 6 < 4 {
            scene.cell(friendX + 3, 11, 2, 4, orange)
            scene.cell(friendX + 3, 16, 2, 1, orange)
        }
        friendX += 9
    }

    // The tips of its crown catch the light one after another; quicker when a chat needs you.
    if !s.twinkle.isEmpty {
        let beat = mood == .needsYou ? 2 : 5
        let lit = (tick / beat) % (s.twinkle.count * 2)
        if lit % 2 == 0, s.twinkle.indices.contains(lit / 2) {
            let pt = s.twinkle[lit / 2]
            if pt.count >= 2 { body.dot(CGFloat(pt[0]) / 2, CGFloat(pt[1]) / 2, 0.5, 0.5, .white) }
        }
    }

    // Eggs: one per finished task. When everything is done they rock for joy.
    let count = min(max(eggs, 0), 4)
    let firstEgg = max(27, friendX + 1)
    for i in 0..<count {
        var lift = 0
        if mood == .done { lift = (tick + i * 2) % 4 == 1 ? -1 : 0 }
        if mood == .egg && i == count - 1 && tick % 12 == 0 { lift = -2 }
        drawEgg(scene, x: CGFloat(firstEgg + i * 6), y: CGFloat(22 + lift))
    }
}

/// A small still picture of a bird, for the menu bar and the menus.
func birdImage(kind: String, height: CGFloat) -> NSImage {
    let unit = height / 20
    let size = NSSize(width: 16 * unit, height: height)
    return NSImage(size: size, flipped: true) { _ in
        guard let ctx = NSGraphicsContext.current?.cgContext, let s = species(kind) else { return false }
        let p = Painter(ctx: ctx, unit: unit)
        drawBody(p, s, rows: 0..<20)
        drawEyes(p, s, .open, glance: 0)
        return true
    }
}

/// The Dock picture: the chicken on a square of sky.
func appIcon() -> NSImage {
    let side: CGFloat = 256
    return NSImage(size: NSSize(width: side, height: side), flipped: true) { rect in
        guard let ctx = NSGraphicsContext.current?.cgContext, let s = species("chicken") else { return false }
        let ground = NSBezierPath(roundedRect: rect.insetBy(dx: 12, dy: 12), xRadius: 48, yRadius: 48)
        hexColor("#bfe0f5").setFill()
        ground.fill()
        ctx.setShouldAntialias(false)
        let unit: CGFloat = 9
        let p = Painter(ctx: ctx, unit: unit).moved((side / unit - 16) / 2, (side / unit - 20) / 2)
        drawBody(p, s, rows: 0..<20)
        drawEyes(p, s, .open, glance: 0)
        return true
    }
}

/// A helper chick on the perch: a half-size copy of the bird, its top-left at (x, y) in points (16 x 20 at unit 2).
func drawChick(_ ctx: CGContext, kind: String, x: CGFloat, y: CGFloat, unit: CGFloat, hop: Bool, flip: Bool = false) {
    guard let s = species(kind) else { return }
    ctx.saveGState()
    ctx.setShouldAntialias(false)
    ctx.translateBy(x: x, y: y - (hop ? unit : 0))
    if flip { ctx.translateBy(x: 8 * unit, y: 0); ctx.scaleBy(x: -1, y: 1) }
    let p = Painter(ctx: ctx, unit: unit).moved(0, 0, scale: 0.5)
    drawBody(p, s, rows: 0..<20)
    drawEyes(p, s, .open, glance: 0)
    ctx.restoreGState()
}

/// A small egg for the nest, its top-left at (x, y) in points (6 x 7).
func drawNestEgg(_ ctx: CGContext, x: CGFloat, y: CGFloat, tint: NSColor? = nil) {
    let ink = hexColor("#2a2433"), shell = tint ?? hexColor("#fbf1dc")
    ctx.setFillColor(ink.cgColor)
    ctx.fill(CGRect(x: x + 2, y: y, width: 2, height: 1))
    ctx.fill(CGRect(x: x + 1, y: y + 1, width: 1, height: 1)); ctx.fill(CGRect(x: x + 4, y: y + 1, width: 1, height: 1))
    ctx.fill(CGRect(x: x, y: y + 2, width: 1, height: 4)); ctx.fill(CGRect(x: x + 5, y: y + 2, width: 1, height: 4))
    ctx.setFillColor(shell.cgColor)
    ctx.fill(CGRect(x: x + 2, y: y + 1, width: 2, height: 1)); ctx.fill(CGRect(x: x + 1, y: y + 2, width: 4, height: 5))
    ctx.setFillColor(NSColor.white.cgColor)
    ctx.fill(CGRect(x: x + 1, y: y + 2, width: 1, height: 2))
}
