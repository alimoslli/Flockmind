import AppKit

// The flock's home on the edge of your screen. Seven homes to choose from, each drawn on a grid of 2-point squares
// with the birds' own dark outline, each with its own thing sticking out of it for the birds to stand on (a log beam,
// the astronauts' walkway, a pier, a light bridge, a tether rope, a mill's walkway, a branch) and its own signboard
// hanging under it, where the birds say what they're doing. The same drawings as the preview page.

struct HomeTheme {
    let key: String
    let name: String
    let note: String
    /// Where the perch comes out of the home, in squares from its top-left (x on the side facing the perch).
    let perchAt: CGPoint
    /// The ropes the signboard hangs on (nil: the sign is projected, not hung).
    let rope: String?
    /// Where eggs go in, in points from the home's top-left.
    let door: CGPoint
}

let homeThemes: [HomeTheme] = [
    HomeTheme(key: "honey", name: "Honey", note: "A cosy cabin; its chimney smokes while chats work", perchAt: CGPoint(x: 1, y: 26), rope: "#a8733c", door: CGPoint(x: 24, y: 64)),
    HomeTheme(key: "rocket", name: "Rocket", note: "Its engine fires while a chat works", perchAt: CGPoint(x: 4.5, y: 25), rope: "#6c7586", door: CGPoint(x: 24, y: 38)),
    HomeTheme(key: "lighthouse", name: "Lighthouse", note: "Its lamp sweeps when a chat needs you", perchAt: CGPoint(x: 6, y: 26), rope: "#d8c08a", door: CGPoint(x: 24, y: 62)),
    HomeTheme(key: "ufo", name: "UFO", note: "Its beam shines when a chat needs you", perchAt: CGPoint(x: 0.5, y: 15), rope: nil, door: CGPoint(x: 24, y: 38)),
    HomeTheme(key: "balloon", name: "Balloon", note: "It lifts while chats work", perchAt: CGPoint(x: 7.5, y: 29), rope: "#7a5a3a", door: CGPoint(x: 24, y: 56)),
    HomeTheme(key: "windmill", name: "Windmill", note: "Its sails turn while chats work", perchAt: CGPoint(x: 4, y: 22), rope: "#2f5f9a", door: CGPoint(x: 24, y: 62)),
    HomeTheme(key: "treehouse", name: "Treehouse", note: "Its lantern glows while chats work", perchAt: CGPoint(x: 9.5, y: 25), rope: "#8a5a30", door: CGPoint(x: 28, y: 32)),
]

/// Older homes that were retired move into Honey.
func homeTheme(_ key: String) -> HomeTheme { homeThemes.first { $0.key == key } ?? homeThemes[0] }

/// What a home reacts to.
struct HomeState {
    var eggs = 0
    var working = false
    var needs = false
    /// Milliseconds, for the flame, the flag and the lamp.
    var t: Double = 0
}

/// The house is 48 points wide and 78 tall.
let houseWidth: CGFloat = 48
let houseHeight: CGFloat = 78
/// How far down the home its perch comes out, in points.
func perchDrop(_ theme: HomeTheme) -> CGFloat { theme.perchAt.y * 2 }

private var colorCache: [String: NSColor] = [:]
private func color(_ hex: String) -> NSColor {
    if let known = colorCache[hex] { return known }
    let made = hexColor(hex)
    colorCache[hex] = made
    return made
}
private func rgba(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat) -> NSColor {
    NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: max(0, min(1, a)))
}
private func frac(_ v: CGFloat) -> CGFloat { v - floor(v) }

/// Paints 2-point squares, from a top-left origin, in a flipped context.
struct Squares {
    let ctx: CGContext
    let ox: CGFloat
    let oy: CGFloat
    let size: CGFloat = 2

    func px(_ x: CGFloat, _ y: CGFloat, _ hex: String, _ w: CGFloat = 1, _ h: CGFloat = 1) {
        pa(x, y, color(hex), w, h)
    }
    func pa(_ x: CGFloat, _ y: CGFloat, _ c: NSColor, _ w: CGFloat = 1, _ h: CGFloat = 1) {
        guard w > 0, h > 0 else { return }
        ctx.setFillColor(c.cgColor)
        ctx.fill(CGRect(x: ox + x * size, y: oy + y * size, width: w * size, height: h * size))
    }
}

private let ink = "#2a2433"

private let pixelFont: [Character: [String]] = [
    "M": ["#...#", "##.##", "#.#.#", "#...#", "#...#"], "Y": ["#.#", "#.#", ".#.", ".#.", ".#."], "F": ["###", "#..", "##.", "#..", "#.."],
    "L": ["#..", "#..", "#..", "#..", "###"], "O": ["###", "#.#", "#.#", "#.#", "###"], "C": ["###", "#..", "#..", "#..", "###"],
    "K": ["#.#", "#.#", "##.", "#.#", "#.#"], " ": ["..", "..", "..", "..", ".."],
]

/// Writes words centred in a box, each dot `dot` squares wide, so labels on the homes stay sharp.
private func letters(_ s: Squares, _ text: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ hex: String, dot: CGFloat = 0.5) {
    let glyphs = text.map { pixelFont[$0] ?? pixelFont[" "]! }
    let wide = (glyphs.reduce(CGFloat(-1)) { $0 + CGFloat($1[0].count + 1) }) * dot
    var tx = x + (w - wide) / 2
    for glyph in glyphs {
        for (gy, row) in glyph.enumerated() {
            for (gx, on) in row.enumerated() where on == "#" { s.px(tx + CGFloat(gx) * dot, y + CGFloat(gy) * dot, hex, dot, dot) }
        }
        tx += CGFloat(glyph[0].count + 1) * dot
    }
}

/// A stepped round shape with a one-square ring.
private func disc(_ s: Squares, _ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat, _ fill: String, _ ring: String) {
    var y = -r - 1
    while y <= r + 1 {
        var x = -r - 1
        while x <= r + 1 {
            let d = hypot(x + 0.5, y + 0.5)
            if d <= r { s.px(cx + x, cy + y, fill) } else if d <= r + 1 { s.px(cx + x, cy + y, ring) }
            x += 1
        }
        y += 1
    }
}

/// Draws a home with its top-left at (x, y): 48 x 78 points.
func drawHouse(_ ctx: CGContext, x: CGFloat, y: CGFloat, theme: HomeTheme, state st: HomeState) {
    let s = Squares(ctx: ctx, ox: x, oy: y)
    switch theme.key {
    case "rocket": drawRocket(s, st)
    case "lighthouse": drawLighthouse(s, st)
    case "ufo": drawUFO(s, st)
    case "balloon": drawBalloon(s, st)
    case "windmill": drawWindmill(s, st)
    case "treehouse": drawTreehouse(s, st)
    default: drawHoney(s, st)
    }
}

/// Where eggs go in, from the house's top-left, in points.
func houseDoor(_ theme: HomeTheme) -> CGPoint { theme.door }

// ---- Honey: a cosy cabin. Shingled roof, a chimney that smokes, a honeycomb window, a lantern by the door ----

private func drawHoney(_ s: Squares, _ st: HomeState) {
    let t = CGFloat(st.t), working = st.working
    s.px(16, 1, ink, 5, 8); s.px(17, 2, "#8a4b3a", 3, 7); s.px(17, 2, "#a65d48", 1, 7); s.px(15.5, 0.5, ink, 6, 2); s.px(16, 1, "#6d3a2d", 5, 1)
    if working {
        for k in 0..<3 {
            let p = frac(t / 900 + CGFloat(k) / 3)
            s.pa(18 + sin(p * 6 + CGFloat(k)) * 1.2, -1 - p * 7, rgba(235, 235, 245, (1 - p) * 0.8), 2 - p, 2 - p)
        }
    }
    for y in 2...12 {
        let yy = CGFloat(y)
        let half = min(13, 1 + (yy - 2) * 1.25), x1 = (12 - half).rounded(), x2 = (12 + half).rounded()
        s.px(x1, yy, ink, x2 - x1, 1)
        if y > 2 && x2 - x1 > 2 {
            let row = (y - 3) / 2, tone = ["#7a4a2a", "#8f5a32", "#a46a3a"][row % 3]
            s.px(x1 + 1, yy, tone, x2 - x1 - 2, 1)
            var x = x1 + 1 + CGFloat(row % 2) * 2
            while x < x2 - 1 { s.px(x, yy, "#5e3820", 1, 1); x += 4 }
            s.px(x1 + 1, yy, "#c48a52", 1, 1)
        }
    }
    s.px(-0.5, 12, ink, 25, 1.5); s.px(0, 12, "#5e3820", 24, 0.5)
    s.px(1, 13, ink, 22, 23)
    var y: CGFloat = 14
    while y < 35 { s.px(2, y, "#d9a35f", 20, 2); s.px(2, y, "#efc88f", 20, 0.5); s.px(2, y + 2, "#a8733c", 20, 1); y += 3 }
    y = 14
    while y < 35 { s.px(1.5, y + 0.5, "#8f5a32", 1, 1.5); s.px(21.5, y + 0.5, "#8f5a32", 1, 1.5); y += 3 }
    let hx: CGFloat = 12, hy: CGFloat = 18
    let lit = working ? (sin(t / 300) > -0.3 ? "#ffd66b" : "#ffc23f") : "#e8b24a"
    let rows: [(CGFloat, CGFloat, CGFloat)] = [(2, 0, 4), (1, 1, 6), (0, 2, 8), (0, 3, 8), (1, 4, 6), (2, 5, 4)]
    for (dx, dy, w) in rows { s.px(hx - 4 + dx - 0.5, hy + dy - 0.5, ink, w + 1, 1) }
    for (dx, dy, w) in rows { s.px(hx - 4 + dx, hy + dy, lit, w, 0.5) }
    s.px(hx - 0.25, hy, ink, 0.5, 6); s.px(hx - 4, hy + 2.75, ink, 8, 0.5)
    if st.eggs > 0 { s.px(hx + 1, hy + 3.5, "#fbf1dc", 2, 1.5); s.px(hx + 1, hy + 3.5, "#ffffff", 0.5, 0.5) }
    s.px(9, 26, ink, 6, 10); s.px(9.5, 25.5, ink, 5, 1); s.px(10, 26.5, "#6d3a2d", 4, 9.5); s.px(10, 26.5, "#8a4b3a", 1, 9.5); s.px(13, 31, "#ffd23f", 0.5, 0.5)
    s.px(6, 23, ink, 12, 3); s.px(6.5, 23.5, "#fff8ea", 11, 2)
    letters(s, "MY FLOCK", 6.5, 23.75, 11, ink, dot: 0.3)
    s.px(4, 27, ink, 3, 4); s.px(4.5, 27.5, working ? "#ffe9a8" : "#c9a86a", 2, 3); s.px(5, 26, ink, 1, 1)
    if working { s.pa(3, 26.5, rgba(255, 220, 120, 0.25), 5, 5) }
    s.px(0, 36, ink, 24, 3)
    var x: CGFloat = 0.5, k = 0
    while x < 23.5 { s.px(x, 36.5, ["#9aa2b4", "#8590a4", "#b0b7c6"][k % 3], 2.5, 2); x += 3; k += 1 }
}

// ---- Rocket: retro, riveted, ready. Its antenna blinks, and it fires up and puffs smoke while chats work ----

private func drawRocket(_ s: Squares, _ st: HomeState) {
    let t = CGFloat(st.t), c: CGFloat = 12
    s.px(c - 0.25, -1, ink, 0.5, 3); s.px(c - 0.75, -2, Int(t / 500) % 2 == 1 ? "#ff5252" : "#7a2020", 1.5, 1.5)
    for y in 1...10 {
        let yy = CGFloat(y), half = min(8, 0.5 + yy * 0.85)
        s.px(c - half - 0.5, yy, ink, half * 2 + 1, 1)
        s.px(c - half, yy, y < 5 ? "#e85a4f" : "#f2f4f7", half * 2, 1)
        s.px(c - half, yy, y < 5 ? "#ff8a7f" : "#ffffff", 0.5, 1)
        s.px(c + half - 1, yy, y < 5 ? "#b8433a" : "#c8d0dc", 1, 1)
    }
    s.px(3.5, 10, ink, 17, 22); s.px(4.5, 10.5, "#e4e8ee", 15, 21); s.px(4.5, 10.5, "#ffffff", 1, 21); s.px(18.5, 10.5, "#b8c0cc", 1, 21)
    s.px(4.5, 16, "#c8d0dc", 15, 0.5); s.px(4.5, 27, "#c8d0dc", 15, 0.5)
    var x: CGFloat = 6
    while x < 19 { s.px(x, 15.5, "#9aa4b4", 0.5, 0.5); s.px(x, 26.5, "#9aa4b4", 0.5, 0.5); x += 3 }
    s.px(4.5, 24, "#e85a4f", 15, 2); s.px(4.5, 24, "#ff8a7f", 15, 0.5)
    disc(s, c, 19, 3, "#1c2840", ink)
    for k in 0..<8 { let a = CGFloat(k) * .pi / 4; s.px(c - 0.25 + cos(a) * 3.6, 19 - 0.25 + sin(a) * 3.6, "#e0b04a", 0.5, 0.5) }
    s.pa(c - 2, 17, rgba(255, 255, 255, 0.35), 1.5, 1)
    if st.eggs > 0 { s.px(c - 1, 19, "#fbf1dc", 2, 1.5) }
    s.px(6, 28, ink, 12, 3); s.px(6.5, 28.5, "#2a2433", 11, 2); letters(s, "MY FLOCK", 6.5, 28.75, 11, "#f2f4f7", dot: 0.3)
    for i in 0..<7 {
        let w = CGFloat(i / 2 + 1), yy = 26 + CGFloat(i)
        s.px(3.5 - w, yy, ink, w + 0.5, 1); s.px(3.5 - w + 0.5, yy, i % 2 == 1 ? "#e85a4f" : "#f2f4f7", w - 0.5, 1)
        s.px(20.5, yy, ink, w + 0.5, 1); s.px(20.5, yy, i % 2 == 1 ? "#b8433a" : "#c8d0dc", w, 1)
    }
    s.px(c - 4, 32, ink, 8, 2.5); s.px(c - 3.5, 32.5, "#6c7586", 7, 1.5); s.px(c - 3.5, 32.5, "#9aa4b4", 7, 0.5)
    if st.working {
        let f = Int(t / 90) % 3
        s.px(c - 3, 34.5, "#fff3b0", 6, 1); s.px(c - 2.5, 35.5, "#ffcf3f", 5, 1 + (f == 1 ? 0.5 : 0))
        s.px(c - 1.5, 36.5 + (f == 1 ? 0.5 : 0), "#ff9a2e", 3, 1); s.px(c - 0.5, 37.5 + (f == 2 ? 0.5 : 0), "#ff5236", 1, 1)
        for k in 0..<4 {
            let p = frac(t / 700 + CGFloat(k) / 4), odd = CGFloat(k % 2)
            s.pa(c - 5 - p * 6 + odd * 10 + p * 12 * odd, 37 + p * 1.5, rgba(220, 224, 232, (1 - p) * 0.7), 2 + p * 2, 1.5 + p)
        }
    }
}

// ---- Lighthouse: glass lantern room, a railing, red and white bands, rocks and little waves ----

private func drawLighthouse(_ s: Squares, _ st: HomeState) {
    let t = CGFloat(st.t), c: CGFloat = 12, working = st.working, needs = st.needs
    s.px(c - 0.25, -1, ink, 0.5, 3); s.px(c + 0.25, -1, "#e85a4f", 2.5 + sin(t / 200) * 0.5, 1.2)
    for y in 1...3 { let yy = CGFloat(y), half = 1 + yy * 1.4; s.px(c - half - 0.5, yy, ink, half * 2 + 1, 1); s.px(c - half, yy, "#c8473d", half * 2, 1); s.px(c - half, yy, "#e8685e", 0.5, 1) }
    s.px(c - 5, 4, ink, 10, 6)
    let turn = working || needs ? t / 250 : 0
    for k in 0..<4 {
        let lit = needs ? Int(t / 200) % 2 == 0 : working ? Int(floor(turn + CGFloat(k))) % 4 == 0 : k == 1
        s.px(c - 4.5 + CGFloat(k) * 2.25, 4.5, lit ? "#fff3b0" : "#ffe08a", 2, 5)
        if lit { s.px(c - 4.5 + CGFloat(k) * 2.25, 4.5, "#ffffff", 0.5, 5) }
    }
    s.px(c - 4.75, 4.5, ink, 0.25, 5)
    s.px(c - 7, 10, ink, 14, 1.5); s.px(c - 6.5, 10.25, "#3d3352", 13, 0.75)
    var x = c - 6.5
    while x <= c + 6 { s.px(x, 8.5, ink, 0.5, 1.5); x += 1.5 }
    s.px(c - 7, 8.5, ink, 14, 0.5)
    var y: CGFloat = 11.5
    while y <= 34 {
        let half = 4 + (y - 11.5) / 6, band = Int(floor((y - 11.5) / 5)) % 2 == 0
        s.px(c - half - 0.5, y, ink, half * 2 + 1, 1)
        s.px(c - half, y, band ? "#e85a4f" : "#f7f3ea", half * 2, 1)
        s.px(c - half, y, band ? "#ff8a7f" : "#ffffff", 0.75, 1)
        s.px(c + half - 1.5, y, band ? "#b8473d" : "#d9d2c4", 1.5, 1)
        y += 1
    }
    s.px(c - 1.5, 15, ink, 3, 3); s.px(c - 1, 15.5, st.eggs > 0 ? "#fbf1dc" : "#2a2433", 2, 2)
    s.px(c - 6.5, 22.5, ink, 13, 3); s.px(c - 6, 23, "#f7f3ea", 12, 2); letters(s, "MY FLOCK", c - 6, 23.25, 12, ink, dot: 0.3)
    s.px(c - 2, 29, ink, 4, 6); s.px(c - 1.5, 29.5, "#5a3a22", 3, 5.5); s.px(c - 1.5, 29.5, "#7a5232", 0.5, 5.5)
    s.px(1, 35, ink, 22, 4)
    x = 1.5
    var k = 0
    while x < 22.5 { s.px(x, 35.5 + CGFloat(k % 2) * 0.5, ["#6c7586", "#8590a4", "#5a636e"][k % 3], 2.25, 3); x += 2.5; k += 1 }
    x = -1
    while x < 25 {
        let up = sin(t / 300 + x) > 0
        s.px(x, 37.5 + (up ? 0 : 0.5), "#4fa3ff", 1.5, 0.5); s.px(x + (up ? 0.5 : 0), 37 + (up ? 0 : 0.5), "#bfe0ff", 0.5, 0.5)
        x += 2
    }
}

// ---- UFO: it hovers. A bird pilot waves from the dome, the rim lights chase while chats work, and the tractor beam
// lights up bright when one needs you, with an egg floating in it ----

private func drawUFO(_ s: Squares, _ st: HomeState) {
    let t = CGFloat(st.t), c: CGFloat = 12, working = st.working, needs = st.needs, on = working || needs
    let hv: CGFloat = on ? (sin(t / 450) * 2).rounded() / 2 : 0
    s.px(0, 35.5, ink, 24, 3.5); s.px(0.5, 36, "#5f8f4e", 23, 1); s.px(0.5, 37, "#4b7540", 23, 2)
    s.px(c - 7, 35.5, needs ? "#bff3ff" : "#7fd0e8", 14, 0.5); s.pa(c - 5, 36, rgba(30, 30, 50, 0.35), 10 - hv, 0.5)
    if on {
        let a = needs ? 0.42 + sin(t / 200) * 0.12 : 0.16
        var y: CGFloat = 19
        while y < 35.5 { let half = 2 + (y - 19) * 0.33; s.pa(c - half, y, rgba(160, 240, 255, a), half * 2, 0.5); y += 0.5 }
        for k in 0..<3 {
            let yy = 19 + (t / 40 + CGFloat(k) * 5.5).truncatingRemainder(dividingBy: 16.5), half = 2 + (yy - 19) * 0.33
            s.pa(c - half, yy, rgba(255, 255, 255, needs ? 0.55 : 0.3), half * 2, 0.5)
        }
        if st.eggs > 0 {
            let ey = 29 - abs(sin(t / 600)) * 3
            s.px(c - 1, ey, ink, 2.5, 3); s.px(c - 0.5, ey + 0.5, "#fbf1dc", 1.5, 2); s.px(c - 0.5, ey + 0.5, "#ffffff", 0.5, 0.5)
        }
    }
    s.px(c - 0.25, 0.5 + hv, ink, 0.5, 3)
    s.px(c - 0.75, hv, (Int(t / 500) % 2 == 1 && working) || needs ? "#ff5252" : "#ffd23f", 1.5, 1)
    for y in 3...11 {
        let yy = CGFloat(y), half = sqrt(max(0, 64 - (yy - 11) * (yy - 11)))
        s.px(c - half - 0.5, yy + hv, ink, half * 2 + 1, 1); s.px(c - half, yy + hv, needs ? "#d6f7ff" : "#a9e1f2", half * 2, 1)
    }
    s.px(c - 5, 5.5 + hv, "#ffffff", 1, 2); s.px(c - 4, 4.5 + hv, "#ffffff", 1, 1)
    s.px(c - 2, 6.5 + hv, ink, 4, 4.5); s.px(c - 1.5, 7 + hv, "#ffd23f", 3, 4); s.px(c - 1.5, 7.5 + hv, "#3d3352", 3, 1)
    s.px(c - 1, 7.5 + hv, "#8fe3ff", 0.75, 0.75); s.px(c + 0.5, 7.5 + hv, "#8fe3ff", 0.75, 0.75)
    s.px(c + 1.5, 9 + hv, "#ff9d2e", 1, 0.5)
    let wave: CGFloat = on ? sin(t / 180).rounded() * 0.5 : 0
    s.px(c - 3, 8 + hv + wave, ink, 1.5, 1.5); s.px(c - 2.75, 8.25 + hv + wave, "#ffd23f", 1, 1)
    for y in 11...18 {
        let yy = CGFloat(y), half = y <= 14 ? 8 + (yy - 11) * 1.4 : 12.2 - (yy - 14) * 1.7
        s.px(c - half - 0.5, yy + hv, ink, half * 2 + 1, 1)
        s.px(c - half, yy + hv, y < 13 ? "#e4e8ee" : y < 15 ? "#c3cad6" : "#8f98aa", half * 2, 1)
    }
    s.px(c - 12, 14 + hv, "#5f6b82", 24, 1)
    for k in 0..<8 {
        let lit = working ? Int(t / 130) % 8 == k : needs ? Int(t / 300) % 2 == k % 2 : k % 4 == 0
        s.px(c - 10.5 + CGFloat(k) * 3, 14 + hv, lit ? (needs ? "#ff5252" : "#ffd23f") : "#4b4560", 1, 1)
    }
    s.px(c - 5, 11.5 + hv, ink, 10, 2); s.px(c - 4.5, 11.75 + hv, "#2a2433", 9, 1.5); letters(s, "MY FLOCK", c - 4.5, 12 + hv, 9, "#9fe3f7", dot: 0.25)
    s.px(c - 2.5, 18 + hv, ink, 5, 1); s.px(c - 2, 18.25 + hv, on ? "#bff3ff" : "#5f6b82", 4, 0.5)
}

// ---- Balloon: striped and tethered. The burner flames and it lifts a little while chats work; when one needs you
// the flame roars and a red pennant waves on the basket ----

private func drawBalloon(_ s: Squares, _ st: HomeState) {
    let t = CGFloat(st.t), c: CGFloat = 12, working = st.working, needs = st.needs, on = working || needs
    let lift: CGFloat = on ? -1 + (sin(t / 700) * 2).rounded() / 2 : 0
    s.px(0, 35.5, ink, 24, 3.5); s.px(0.5, 36, "#6c9a52", 23, 1); s.px(0.5, 37, "#567d42", 23, 2)
    let cols = ["#ff7a59", "#fff4dc", "#ffd23f", "#ff7a59", "#fff4dc", "#ffd23f"]
    for y in 0...21 {
        let yy = CGFloat(y)
        let half = y <= 10 ? sqrt(max(0, 110 - (yy - 10.5) * (yy - 10.5))) : 10.5 - (yy - 10) * 0.7
        if half <= 0.5 { continue }
        let L = c - half, row = yy + lift
        s.px(L - 0.5, row, ink, half * 2 + 1, 1)
        var x = L
        while x < c + half { let g = min(5, Int(floor((x - L) / (half * 2) * 6))); s.px(x, row, cols[g], 0.5, 1); x += 0.5 }
        s.pa(c + half - 1.5, row, rgba(60, 30, 40, 0.18), 1.5, 1); s.pa(L, row, rgba(255, 255, 255, 0.35), 0.5, 1)
    }
    s.px(c - 7, 11.5 + lift, ink, 14, 2.5); s.px(c - 6.5, 12 + lift, "#3e6fb0", 13, 1.5); letters(s, "MY FLOCK", c - 6.5, 12.2 + lift, 13, "#ffffff", dot: 0.25)
    var y: CGFloat = 21
    while y < 27 { s.px(c - 3 + (y - 21) * 0.3, y + lift, "#7a5a3a", 0.5, 0.5); s.px(c + 2.5 - (y - 21) * 0.3, y + lift, "#7a5a3a", 0.5, 0.5); y += 0.5 }
    s.px(c - 1.5, 23.5 + lift, ink, 3, 1.5); s.px(c - 1, 23.75 + lift, "#9aa2b4", 2, 1)
    if on {
        let f = needs ? 2.5 + abs(sin(t / 90)) : 1 + abs(sin(t / 140)) * 0.8
        s.px(c - 0.75, 23.5 + lift - f, "#ffb23f", 1.5, f); s.px(c - 0.25, 23.5 + lift - f * 0.6, "#fff2a8", 0.5, f * 0.6)
    }
    s.px(c - 4.5, 26.5 + lift, ink, 9, 7); s.px(c - 4, 27 + lift, "#c48a4f", 8, 6); s.px(c - 4.5, 26.5 + lift, "#8a5a30", 9, 1)
    for row in 28..<33 {
        var x = c - 4 + CGFloat(row % 2) * 0.5
        while x < c + 4 { s.px(x, CGFloat(row) + lift, "#a8703c", 0.5, 0.5); x += 1 }
    }
    s.px(c - 6, 28 + lift, ink, 1.5, 2.5); s.px(c - 5.75, 28.5 + lift, "#d8c49a", 1, 1.5)
    s.px(c + 4.5, 28 + lift, ink, 1.5, 2.5); s.px(c + 4.75, 28.5 + lift, "#d8c49a", 1, 1.5)
    if st.eggs > 0 { s.px(c - 1, 25.5 + lift, ink, 2.5, 2); s.px(c - 0.5, 25.75 + lift, "#fbf1dc", 1.5, 1.5) }
    if needs {
        let fl = sin(t / 150).rounded() * 0.5
        s.px(c + 3.5, 23 + lift, ink, 0.5, 4); s.px(c + 4, 23 + lift + fl, "#ff5252", 2, 1); s.px(c + 6, 23.25 + lift + fl, "#ff5252", 1, 0.5)
    }
}

// ---- Windmill: a plaster mill in a tulip field. Its sails turn while chats work; a red flag goes up on the cap when
// one needs you ----

private func drawWindmill(_ s: Squares, _ st: HomeState) {
    let t = CGFloat(st.t), c: CGFloat = 12, working = st.working, needs = st.needs
    s.px(0, 35.5, ink, 24, 3.5); s.px(0.5, 36, "#6c9a52", 23, 3)
    for k in 0..<8 {
        let tx = 0.5 + CGFloat(k) * 3 + (k > 3 ? 1.5 : 0)
        if abs(tx - c) < 3 { continue }
        s.px(tx + 0.25, 34.5, "#3f6b34", 0.5, 1.5); s.px(tx, 33.5, ["#ff5d6c", "#ffd23f", "#ff8fb1"][k % 3], 1, 1)
    }
    var y: CGFloat = 13
    while y < 35.5 {
        let half = 5 + (y - 13) * 0.14
        s.px(c - half - 0.5, y, ink, half * 2 + 1, 1); s.px(c - half, y, "#f3e8d2", half * 2, 1); s.px(c + half - 1.5, y, "#dccbaa", 1.5, 1)
        y += 1
    }
    s.px(c - 8, 22, ink, 16, 1.5); s.px(c - 7.5, 22.25, "#8a5a30", 15, 0.75)
    var x = c - 7
    while x < c + 7 { s.px(x, 23.5, "#8a5a30", 0.5, 1.5); x += 2 }
    s.px(c - 1.5, 16, ink, 3, 3.5); s.px(c - 1, 16.5, working ? "#ffe39a" : "#9cc4dc", 2, 2.5); s.px(c - 0.25, 16.5, ink, 0.5, 2.5)
    s.px(c - 2, 29.5, ink, 4, 6); s.px(c - 1.5, 30, "#4f7fb0", 3, 5.5); s.px(c - 1.5, 30, "#6f9fd0", 0.5, 5.5); s.px(c + 0.75, 32.5, "#ffd23f", 0.5, 0.5)
    s.px(c - 5, 25.5, ink, 10, 2.5); s.px(c - 4.5, 26, "#ffffff", 9, 1.5); letters(s, "MY FLOCK", c - 4.5, 26.2, 9, "#2f5f9a", dot: 0.25)
    if st.eggs > 0 { s.px(c + 3, 20.5, ink, 2, 1.5); s.px(c + 3.25, 20.75, "#fbf1dc", 1.5, 1) }
    for yy in 8...13 {
        let row = CGFloat(yy), half = sqrt(max(0, 36 - (13 - row) * (13 - row))) * 1.05
        s.px(c - half - 0.5, row, ink, half * 2 + 1, 1); s.px(c - half, row, yy % 2 == 1 ? "#7a5a3a" : "#8f6a44", half * 2, 1)
    }
    if needs {
        let fl = sin(t / 140).rounded() * 0.5
        s.px(c - 0.25, 3, ink, 0.5, 5); s.px(c + 0.25, 3 + fl, "#ff5252", 3, 1.5)
    }
    let a0: CGFloat = working || needs ? t / 700 : 0.35
    for k in 0..<4 {
        let a = a0 + CGFloat(k) * .pi / 2, ux = cos(a), uy = sin(a), vx = -uy, vy = ux
        var r: CGFloat = 1.5
        while r <= 11 {
            s.px(c + ux * r - 0.25, 10.5 + uy * r - 0.25, "#6d4a2a", 0.5, 0.5)
            if r > 3 {
                var q: CGFloat = 0.75
                while q <= 3 {
                    let frame = Int((r * 2).rounded()) % 3 == 0 || q > 2.6
                    s.px(c + ux * r + vx * q - 0.25, 10.5 + uy * r + vy * q - 0.25, frame ? "#6d4a2a" : "#fff8ea", 0.5, 0.5)
                    q += 0.5
                }
            }
            r += 0.5
        }
    }
    disc(s, c, 10.5, 1, "#3d3352", ink)
}

// ---- Treehouse: a little house up in a leafy tree, a rope ladder for its door. A lantern glows and the leaves
// rustle while chats work; the porch bell rings when one needs you ----

private func drawTreehouse(_ s: Squares, _ st: HomeState) {
    let t = CGFloat(st.t), c: CGFloat = 12, working = st.working, needs = st.needs
    s.px(0, 35.5, ink, 24, 3.5); s.px(0.5, 36, "#6c9a52", 23, 3); s.px(c - 4, 34.5, "#6d4a2a", 2, 1); s.px(c + 2, 34.5, "#6d4a2a", 2, 1)
    s.px(c - 2.5, 20, ink, 5, 16); s.px(c - 2, 20, "#8a5a30", 4, 16)
    var y: CGFloat = 21
    while y < 35 { s.px(c - 1 + (Int(y) % 2 == 1 ? 1 : 0), y, "#6d4a2a", 1, 1.5); y += 2.5 }
    s.px(c - 2, 20, "#a8703c", 0.75, 16)
    let rus: CGFloat = working || needs ? sin(t / 260).rounded() * 0.5 : 0
    let blobs: [(CGFloat, CGFloat, CGFloat, String)] = [(4, 8, 4, "#4f8a4a"), (20, 8, 4, "#4f8a4a"), (8, 4, 4.5, "#5e9e52"), (16, 4, 4.5, "#5e9e52"), (12, 3, 4, "#6fb35e")]
    for (lx, ly, r, col) in blobs { disc(s, lx + rus * (lx < c ? -1 : 1), ly, r, col, ink) }
    for (lx, ly) in [(6, 2), (15, 1.5), (19, 6), (3, 7), (10, 5)] as [(CGFloat, CGFloat)] { s.px(lx + rus, ly, "#9bd47f", 1, 1) }
    for yy in 6...11 {
        let row = CGFloat(yy), half = 2 + (row - 6) * 1.4
        s.px(c - half - 0.5, row, ink, half * 2 + 1, 1); s.px(c - half, row, yy % 2 == 1 ? "#c8453a" : "#e05a4a", half * 2, 1)
    }
    s.px(c - 7, 11.5, ink, 14, 9)
    y = 12
    while y < 20 { s.px(c - 6.5, y, "#d9a35f", 13, 1.5); s.px(c - 6.5, y + 1.5, "#a8733c", 13, 0.5); y += 2 }
    disc(s, c - 3, 15, 1.5, working ? "#ffe39a" : "#9cc4dc", ink)
    s.px(c + 1.5, 13.5, ink, 3.5, 6.5); s.px(c + 2, 14, "#6d3a2d", 2.5, 6); s.px(c + 4, 17, "#ffd23f", 0.5, 0.5)
    s.px(c - 5.5, 18, ink, 7, 2); s.px(c - 5, 18.25, "#fff8ea", 6, 1.5); letters(s, "MY FLOCK", c - 5, 18.45, 6, ink, dot: 0.2)
    if st.eggs > 0 { s.px(c - 6, 10, ink, 3, 2); s.px(c - 5.5, 10.25, "#fbf1dc", 2, 1.5) }
    s.px(c - 8, 20, ink, 16, 1.5); s.px(c - 7.5, 20.25, "#8a5a30", 15, 0.75)
    y = 21.5
    while y < 35.5 { s.px(c + 4, y, "#c8b48a", 0.5, 0.5); s.px(c + 7, y, "#c8b48a", 0.5, 0.5); y += 0.5 }
    y = 23
    while y < 35 { s.px(c + 4, y, "#8a5a30", 3.5, 0.5); y += 2.5 }
    s.px(c - 11, 15, "#6d4a2a", 4, 0.75)
    let sw: CGFloat = working ? sin(t / 500).rounded() * 0.5 : 0
    s.px(c - 10 + sw, 15.75, ink, 0.5, 1.5); s.px(c - 10.75 + sw, 17, ink, 2, 2.5); s.px(c - 10.25 + sw, 17.5, working ? "#ffe39a" : "#c9a86a", 1, 1.5)
    if working { s.pa(c - 12 + sw, 16.5, rgba(255, 220, 120, 0.25), 4.5, 4) }
    let ring: CGFloat = needs ? sin(t / 90).rounded() * 0.5 : 0
    s.px(c + 6.5, 12, "#6d4a2a", 0.5, 2); s.px(c + 5.75 + ring, 14, ink, 2, 2); s.px(c + 6.25 + ring, 14.25, "#ffd23f", 1, 1.5)
    if needs { s.px(c + 8.5, 13.5, "#ffffff", 1, 0.5); s.px(c + 8.5, 15, "#ffffff", 1, 0.5); s.px(c + 9, 14.25, "#ffffff", 1, 0.5) }
}

// ---- What sticks out of each home, for the birds to stand on ----

/// The scale the perches and signboards are drawn at: they were drawn for homes at 3.2 points a square; here a square
/// is 2 points.
let homeArtScale: CGFloat = 0.625

private func box(_ g: CGContext, _ hex: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) {
    g.setFillColor(color(hex).cgColor); g.fill(CGRect(x: x, y: y, width: w, height: h))
}
private func boxA(_ g: CGContext, _ c: NSColor, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) {
    g.setFillColor(c.cgColor); g.fill(CGRect(x: x, y: y, width: w, height: h))
}

/// Draws the perch of `theme` from its far tip `x0` to where it meets the home `x1`, the birds standing on line `y`.
/// Drawn in the perch's own units (see `homeArtScale`): the caller scales and mirrors the context.
func drawPerchBeam(_ g: CGContext, theme: HomeTheme, x0: CGFloat, x1: CGFloat, y: CGFloat, state st: HomeState) {
    let t = CGFloat(st.t), on = st.working || st.needs
    switch theme.key {
    case "rocket":
        // The crew walkway astronauts use: a steel deck with a handrail, a truss under it and a hatch room at the rocket.
        box(g, ink, x0, y - 1, x1 - x0, 8); box(g, "#c8d0dc", x0 + 2, y + 1, x1 - x0 - 2, 4); box(g, "#eef1f5", x0 + 2, y + 1, x1 - x0 - 2, 1.5)
        box(g, ink, x0, y + 22, x1 - x0, 4)
        g.setStrokeColor(color("#6c7586").cgColor); g.setLineWidth(2); g.beginPath()
        var x = x0 + 2
        while x < x1 - 10 { g.move(to: CGPoint(x: x, y: y + 7)); g.addLine(to: CGPoint(x: x + 18, y: y + 22)); g.move(to: CGPoint(x: x + 18, y: y + 7)); g.addLine(to: CGPoint(x: x + 18, y: y + 22)); x += 18 }
        g.strokePath()
        box(g, ink, x0, y - 22, x1 - x0 - 24, 2.5)
        x = x0 + 4
        while x < x1 - 26 { box(g, ink, x, y - 22, 2.5, 22); x += 54 }
        for k in 0..<4 { box(g, k % 2 == 1 ? ink : "#ffd23f", x0 + CGFloat(k) * 6, y + 1, 6, 4) }
        box(g, ink, x1 - 26, y - 30, 28, 32); box(g, "#f2f4f7", x1 - 24, y - 28, 24, 28); box(g, "#9fd8ef", x1 - 19, y - 22, 12, 9)
        box(g, Int(t / 600) % 2 == 1 ? "#5cf2a6" : "#2f7a55", x1 - 5, y - 26, 3, 3)
    case "lighthouse":
        // A pier gangway: planks, posts down to the water and rope rails swinging between them.
        box(g, ink, x0, y - 1, x1 - x0, 7)
        var x = x0 + 1, k = 0
        while x < x1 { box(g, k % 2 == 1 ? "#c9a46e" : "#b8915a", x, y + 1, min(11, x1 - x), 3); x += 12; k += 1 }
        var posts: [CGFloat] = []
        x = x0 + 4
        while x < x1 - 4 { posts.append(x); x += 70 }
        posts.append(x1 - 6)
        for p in posts { box(g, ink, p - 1, y - 18, 6, 48); box(g, "#8f6438", p, y - 17, 4, 46); box(g, "#f7f3ea", p, y - 17, 4, 4) }
        g.setStrokeColor(color("#d8c49a").cgColor); g.setLineWidth(2)
        for i in 0..<(posts.count - 1) {
            let a = posts[i] + 2, b = posts[i + 1] + 2
            g.beginPath(); g.move(to: CGPoint(x: a, y: y - 14)); g.addQuadCurve(to: CGPoint(x: b, y: y - 14), control: CGPoint(x: (a + b) / 2, y: y - 4)); g.strokePath()
        }
        for p in posts { boxA(g, rgba(74, 144, 200, 0.5), p - 4, y + 28, 12, 2) }
    case "ufo":
        // A light bridge out of the saucer's rim: glowing, see-through, with light running along it.
        g.saveGState()
        g.setShadow(offset: .zero, blur: on ? 12 : 4, color: color("#4fd0ff").cgColor)
        boxA(g, rgba(120, 220, 255, on ? 0.6 : 0.35), x0, y, x1 - x0, 11)
        g.restoreGState()
        box(g, "#e8fbff", x0, y, x1 - x0, 2.5); boxA(g, rgba(40, 150, 210, 0.9), x0, y + 9, x1 - x0, 2)
        var x = x0 + 10
        while x < x1 { boxA(g, rgba(255, 255, 255, 0.35), x, y + 3, 2, 6); x += 30 }
        if on {
            for k in 0..<3 {
                let run = (t / 6 + CGFloat(k) * 140).truncatingRemainder(dividingBy: max(1, x1 - x0))
                boxA(g, rgba(255, 255, 255, 0.9), x1 - run, y + 3, 22, 5)
            }
        }
        box(g, ink, x0 - 8, y - 4, 10, 19); box(g, "#9fe3f7", x0 - 6, y - 2, 6, 15); box(g, "#ffffff", x0 - 5, y, 2, 4)
    case "balloon":
        // The tether rope from the basket to a stake, with little bunting flags under it.
        box(g, ink, x0 - 6, y - 6, 8, 60); box(g, "#8f6438", x0 - 4, y - 4, 4, 56)
        g.beginPath(); g.move(to: CGPoint(x: x0, y: y + 1)); g.addQuadCurve(to: CGPoint(x: x1, y: y + 1), control: CGPoint(x: (x0 + x1) / 2, y: y + 7))
        g.setStrokeColor(color(ink).cgColor); g.setLineWidth(4); g.strokePath()
        g.beginPath(); g.move(to: CGPoint(x: x0, y: y + 1)); g.addQuadCurve(to: CGPoint(x: x1, y: y + 1), control: CGPoint(x: (x0 + x1) / 2, y: y + 7))
        g.setStrokeColor(color("#d8c49a").cgColor); g.setLineWidth(2); g.strokePath()
        let cols = ["#ff7a59", "#ffd23f", "#3e6fb0", "#fff4dc"]
        var x = x0 + 14, k = 0
        while x < x1 - 14 {
            let f = (x - x0) / (x1 - x0), sag = 24 * f * (1 - f) + 1, sw = sin(t / 400 + CGFloat(k)) * 1.5
            g.setFillColor(color(ink).cgColor); g.beginPath()
            g.move(to: CGPoint(x: x - 7, y: y + sag + 2)); g.addLine(to: CGPoint(x: x + 7, y: y + sag + 2)); g.addLine(to: CGPoint(x: x + sw, y: y + sag + 17)); g.fillPath()
            g.setFillColor(color(cols[k % 4]).cgColor); g.beginPath()
            g.move(to: CGPoint(x: x - 5, y: y + sag + 3)); g.addLine(to: CGPoint(x: x + 5, y: y + sag + 3)); g.addLine(to: CGPoint(x: x + sw, y: y + sag + 14)); g.fillPath()
            x += 22; k += 1
        }
    case "windmill":
        // The mill's walkway carried on out: a timber deck and a blue-painted railing with white pickets.
        box(g, ink, x0, y - 1, x1 - x0, 8); box(g, "#8a5a30", x0 + 2, y + 1, x1 - x0 - 2, 4); box(g, "#a8703c", x0 + 2, y + 1, x1 - x0 - 2, 1.5)
        box(g, ink, x0, y - 22, x1 - x0, 4); box(g, "#4f7fb0", x0 + 1, y - 21, x1 - x0 - 1, 2)
        var x = x0 + 2
        while x < x1 { box(g, ink, x, y - 19, 4, 19); box(g, "#fbf8f1", x + 1, y - 18, 2, 17); x += 16 }
    case "treehouse":
        // A branch growing out of the trunk: thick at the tree, thin at the tip, twigs and leaf clusters.
        func shape(_ pts: [CGPoint], _ hex: String) { g.setFillColor(color(hex).cgColor); g.beginPath(); g.addLines(between: pts); g.closePath(); g.fillPath() }
        shape([CGPoint(x: x1 + 2, y: y - 3), CGPoint(x: x0 + 6, y: y), CGPoint(x: x0, y: y + 4), CGPoint(x: x0 + 6, y: y + 7), CGPoint(x: x1 + 2, y: y + 15)], ink)
        shape([CGPoint(x: x1, y: y - 1), CGPoint(x: x0 + 6, y: y + 1.5), CGPoint(x: x0 + 3, y: y + 4), CGPoint(x: x0 + 6, y: y + 5.5), CGPoint(x: x1, y: y + 13)], "#8a5a30")
        shape([CGPoint(x: x1, y: y - 1), CGPoint(x: x0 + 6, y: y + 1.5), CGPoint(x: x0 + 6, y: y + 3), CGPoint(x: x1, y: y + 2)], "#a8703c")
        let rus: CGFloat = st.working ? sin(t / 300) * 1.5 : 0
        func leaf(_ lx: CGFloat, _ ly: CGFloat, _ r: CGFloat) {
            let parts: [(CGFloat, CGFloat, CGFloat)] = [(0, 0, r), (-r * 0.9, r * 0.3, r * 0.75), (r * 0.9, r * 0.25, r * 0.7), (r * 0.2, -r * 0.7, r * 0.7)]
            g.setFillColor(color(ink).cgColor)
            for (dx, dy, rr) in parts { g.fillEllipse(in: CGRect(x: lx + dx - rr - 2, y: ly + dy - rr - 2, width: (rr + 2) * 2, height: (rr + 2) * 2)) }
            g.setFillColor(color("#5e9e52").cgColor)
            for (dx, dy, rr) in parts { g.fillEllipse(in: CGRect(x: lx + dx - rr, y: ly + dy - rr, width: rr * 2, height: rr * 2)) }
            for (dx, dy, rr) in parts { box(g, "#9bd47f", lx + dx - rr / 3, ly + dy - rr / 2, 3, 3) }
        }
        g.setStrokeColor(color(ink).cgColor); g.setLineWidth(3)
        for (f, up) in [(0.25, 1.0), (0.55, -1.0), (0.8, 1.0)] as [(CGFloat, CGFloat)] {
            let x = x0 + (x1 - x0) * f
            g.beginPath(); g.move(to: CGPoint(x: x, y: y + 5)); g.addLine(to: CGPoint(x: x - 14, y: y + 5 + up * 16)); g.strokePath()
            leaf(x - 16 + rus, y + 5 + up * 22, 10)
        }
        leaf(x0 + 2 + rus, y + 2, 9)
    default:
        // Honey: a round log porch beam with bark, rings on its cut end and a carved brace into the wall.
        box(g, ink, x0, y - 1, x1 - x0, 12)
        box(g, "#8f5a32", x0 + 2, y + 1, x1 - x0 - 2, 8); box(g, "#b27842", x0 + 2, y + 1, x1 - x0 - 2, 2)
        var x = x0 + 14
        while x < x1 - 6 { box(g, "#6d4226", x, y + 4, 9, 2); x += 22 }
        g.setFillColor(color(ink).cgColor); g.fillEllipse(in: CGRect(x: x0 + 2 - 5, y: y + 5 - 7, width: 10, height: 14))
        g.setFillColor(color("#e2b273").cgColor); g.fillEllipse(in: CGRect(x: x0 + 2 - 3.5, y: y + 5 - 5.5, width: 7, height: 11))
        box(g, "#b27842", x0 + 1, y + 4, 2, 2)
        g.beginPath(); g.move(to: CGPoint(x: x1 - 2, y: y + 34)); g.addLine(to: CGPoint(x: x1 - 34, y: y + 9))
        g.setStrokeColor(color(ink).cgColor); g.setLineWidth(5); g.strokePath()
        g.beginPath(); g.move(to: CGPoint(x: x1 - 2, y: y + 34)); g.addLine(to: CGPoint(x: x1 - 34, y: y + 9))
        g.setStrokeColor(color("#8f5a32").cgColor); g.setLineWidth(2.5); g.strokePath()
    }
}

// ---- The signboard: what a bird is doing, in big words, on a board that matches its home ----

/// The words on a sign wrap to at most four lines.
private func signFont(_ theme: HomeTheme) -> NSFont {
    theme.key == "rocket" ? NSFont.monospacedSystemFont(ofSize: 18, weight: .medium) : NSFont.systemFont(ofSize: 20, weight: .semibold)
}
private let signLine: CGFloat = 27

func signLines(_ text: String, theme: HomeTheme, width: CGFloat) -> [String] {
    let font = signFont(theme)
    func wide(_ s: String) -> CGFloat { (s as NSString).size(withAttributes: [.font: font]).width }
    var out: [String] = [], line = ""
    for word in text.split(separator: " ").map(String.init) {
        let next = line.isEmpty ? word : line + " " + word
        if wide(next) > width && !line.isEmpty { out.append(line); line = word } else { line = next }
    }
    if !line.isEmpty { out.append(line) }
    if out.count > 4 {
        out = Array(out.prefix(4))
        var last = out[3]
        if let space = last.lastIndex(of: " ") { last = String(last[..<space]) }
        out[3] = last + "…"
    }
    return out
}

/// How tall a sign is, in sign units, for `lines` lines of words.
func signHeight(lines: Int) -> CGFloat { 46 + CGFloat(max(1, lines)) * signLine + 14 }

private func signTag(_ g: CGContext, _ x: CGFloat, _ y: CGFloat, _ text: String, bg: NSColor, fg: NSColor, line: NSColor, mono: Bool) {
    let font = mono ? NSFont.monospacedSystemFont(ofSize: 12, weight: .bold) : NSFont.systemFont(ofSize: 11, weight: .heavy)
    let w = ceil((text as NSString).size(withAttributes: [.font: font]).width) + 12
    boxA(g, line, x - 2, y - 2, w + 4, 20); boxA(g, bg, x, y, w, 16)
    (text as NSString).draw(at: CGPoint(x: x + 6, y: y + 1), withAttributes: [.font: font, .foregroundColor: fg])
}

private func signWords(_ g: CGContext, _ x: CGFloat, _ y: CGFloat, _ lines: [String], theme: HomeTheme, color fg: NSColor, glow: Bool = false) {
    var attrs: [NSAttributedString.Key: Any] = [.font: signFont(theme), .foregroundColor: fg]
    if glow { let sh = NSShadow(); sh.shadowColor = color("#4fd0ff"); sh.shadowBlurRadius = 6; sh.shadowOffset = .zero; attrs[.shadow] = sh }
    for (k, l) in lines.enumerated() { (l as NSString).draw(at: CGPoint(x: x, y: y + CGFloat(k) * signLine - 2), withAttributes: attrs) }
}

/// Draws the sign of `theme` with its top-left at (x, y), `w` x `h` sign units, saying `what` for the bird `who`.
/// `tint` is the bird's own color, for its name tag.
func drawSign(_ g: CGContext, theme: HomeTheme, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, who: String, lines: [String], tint: NSColor, t: Double) {
    let white = NSColor.white, inkC = color(ink)
    switch theme.key {
    case "rocket":
        // A riveted mission-control screen: steel frame, dark glass, glowing green words, a blinking cursor.
        box(g, ink, x - 3, y - 3, w + 6, h + 6); box(g, "#9aa4b4", x, y, w, h); box(g, "#c8d0dc", x, y, w, 3)
        for (rx, ry) in [(6, 6), (w - 10, 6), (6, h - 10), (w - 10, h - 10)] as [(CGFloat, CGFloat)] { box(g, "#6c7586", x + rx, y + ry, 4, 4) }
        box(g, "#0d1a14", x + 14, y + 10, w - 28, h - 20)
        var k: CGFloat = 0
        while k < h - 20 { boxA(g, rgba(92, 242, 166, 0.08), x + 14, y + 10 + k, w - 28, 1); k += 3 }
        let green = color("#5cf2a6")
        signTag(g, x + 22, y + 16, "> " + who, bg: color("#16301f"), fg: green, line: green, mono: true)
        signWords(g, x + 22, y + 40, lines, theme: theme, color: green)
        if Int(t / 500) % 2 == 1 { box(g, "#5cf2a6", x + w - 30, y + h - 22, 7, 3) }
    case "lighthouse":
        // A navy sea-board: rope border and brass corners.
        box(g, ink, x - 3, y - 3, w + 6, h + 6); box(g, "#1f3557", x, y, w, h)
        var k: CGFloat = 0
        while k < w { box(g, Int(k) % 16 != 0 ? "#d8c08a" : "#b89a5c", x + k, y, 6, 4); box(g, Int(k) % 16 != 0 ? "#d8c08a" : "#b89a5c", x + k, y + h - 4, 6, 4); k += 8 }
        k = 0
        while k < h { box(g, Int(k) % 16 != 0 ? "#d8c08a" : "#b89a5c", x, y + k, 4, 6); box(g, Int(k) % 16 != 0 ? "#d8c08a" : "#b89a5c", x + w - 4, y + k, 4, 6); k += 8 }
        for (rx, ry) in [(0, 0), (w - 8, 0), (0, h - 8), (w - 8, h - 8)] as [(CGFloat, CGFloat)] { box(g, "#e0b04a", x + rx, y + ry, 8, 8) }
        signTag(g, x + 14, y + 12, who, bg: color("#e85a4f"), fg: white, line: inkC, mono: false)
        signWords(g, x + 14, y + 36, lines, theme: theme, color: color("#f3f0e6"))
    case "ufo":
        // A hologram projected from the saucer: deep navy glass, a cyan frame, corner marks, a moving scan line.
        g.setFillColor(rgba(159, 216, 239, 0.18).cgColor); g.beginPath()
        g.move(to: CGPoint(x: x + w / 2 - 10, y: y - 26)); g.addLine(to: CGPoint(x: x + w / 2 + 10, y: y - 26)); g.addLine(to: CGPoint(x: x + w, y: y)); g.addLine(to: CGPoint(x: x, y: y)); g.closePath(); g.fillPath()
        boxA(g, rgba(16, 40, 70, 0.86), x, y, w, h)
        g.setStrokeColor(color("#9fe3f7").cgColor); g.setLineWidth(2); g.stroke(CGRect(x: x + 1, y: y + 1, width: w - 2, height: h - 2))
        for (cx, cy) in [(x, y), (x + w - 8, y), (x, y + h - 8), (x + w - 8, y + h - 8)] { box(g, "#9fe3f7", cx, cy, 8, 8) }
        let scan = CGFloat(t / 30).truncatingRemainder(dividingBy: max(1, h))
        boxA(g, rgba(159, 227, 247, 0.14), x, y + scan, w, min(6, h - scan))
        signTag(g, x + 14, y + 12, who, bg: color("#9fe3f7"), fg: color("#0f2238"), line: color("#e8fbff"), mono: false)
        signWords(g, x + 14, y + 36, lines, theme: theme, color: color("#e8f9ff"), glow: true)
    case "balloon":
        // A cloth banner: cream canvas, a stitched edge, striped swallowtail ends.
        func tail(_ sx: CGFloat, _ dir: CGFloat) {
            g.setFillColor(inkC.cgColor); g.beginPath()
            g.addLines(between: [CGPoint(x: sx, y: y - 3), CGPoint(x: sx + dir * 26, y: y - 3), CGPoint(x: sx + dir * 14, y: y + h / 2), CGPoint(x: sx + dir * 26, y: y + h + 3), CGPoint(x: sx, y: y + h + 3)]); g.closePath(); g.fillPath()
            g.setFillColor(color("#ff7a59").cgColor); g.beginPath()
            g.addLines(between: [CGPoint(x: sx, y: y), CGPoint(x: sx + dir * 20, y: y), CGPoint(x: sx + dir * 9, y: y + h / 2), CGPoint(x: sx + dir * 20, y: y + h), CGPoint(x: sx, y: y + h)]); g.closePath(); g.fillPath()
        }
        tail(x, -1); tail(x + w, 1)
        box(g, ink, x - 3, y - 3, w + 6, h + 6); box(g, "#fff4dc", x, y, w, h)
        box(g, "#ffd23f", x, y, w, 5); box(g, "#ff7a59", x, y + h - 5, w, 5)
        var k: CGFloat = 6
        while k < w - 6 { box(g, "#d8c49a", x + k, y + 9, 4, 1.5); box(g, "#d8c49a", x + k, y + h - 11, 4, 1.5); k += 8 }
        signTag(g, x + 14, y + 16, who, bg: tint, fg: readable(on: tint), line: inkC, mono: false)
        signWords(g, x + 14, y + 40, lines, theme: theme, color: inkC)
    case "windmill":
        // A painted blue-and-white tile board.
        box(g, ink, x - 3, y - 3, w + 6, h + 6); box(g, "#2f5f9a", x, y, w, h); box(g, "#fbf8f1", x + 6, y + 6, w - 12, h - 12)
        for (cx, cy, dx, dy) in [(x + 6, y + 6, 1, 1), (x + w - 6, y + 6, -1, 1), (x + 6, y + h - 6, 1, -1), (x + w - 6, y + h - 6, -1, -1)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
            box(g, "#2f5f9a", cx + (dx > 0 ? 0 : -10), cy + (dy > 0 ? 0 : -3), 10, 3)
            box(g, "#2f5f9a", cx + (dx > 0 ? 0 : -3), cy + (dy > 0 ? 0 : -10), 3, 10)
            box(g, "#2f5f9a", cx + dx * 5 - 1.5, cy + dy * 5 - 1.5, 3, 3)
        }
        signTag(g, x + 16, y + 14, who, bg: tint, fg: readable(on: tint), line: inkC, mono: false)
        signWords(g, x + 16, y + 38, lines, theme: theme, color: color("#1f3557"))
    case "treehouse":
        // A bark board framed by crossed twigs, with leaves at the corners.
        box(g, ink, x - 3, y - 3, w + 6, h + 6); box(g, "#8a5a30", x, y, w, h); box(g, "#f3e6c8", x + 7, y + 7, w - 14, h - 14)
        box(g, "#6d4a2a", x - 8, y + 2, 20, 4); box(g, "#6d4a2a", x + w - 12, y + h - 6, 20, 4); box(g, "#6d4a2a", x + w - 12, y + 2, 20, 4); box(g, "#6d4a2a", x - 8, y + h - 6, 20, 4)
        for (lx, ly) in [(x - 6, y - 6), (x + w - 2, y - 6), (x - 6, y + h - 2), (x + w - 2, y + h - 2)] { box(g, "#5e9e52", lx, ly, 8, 8); box(g, "#9bd47f", lx + 2, ly + 2, 3, 3) }
        signTag(g, x + 16, y + 15, who, bg: tint, fg: readable(on: tint), line: inkC, mono: false)
        signWords(g, x + 16, y + 39, lines, theme: theme, color: color("#2a1a10"))
    default:
        // Honey: a carved wooden plank, with a drip of honey at one corner.
        box(g, ink, x - 3, y - 3, w + 6, h + 6); box(g, "#c8914f", x, y, w, h)
        var k: CGFloat = 0
        while k < h { box(g, Int(k) % 16 != 0 ? "#bd8646" : "#d39c5a", x, y + k, w, min(4, h - k)); k += 8 }
        box(g, "#e2b273", x, y, w, 3); box(g, "#9c6a34", x, y + h - 4, w, 4)
        box(g, "#ffb92e", x + w - 30, y + h, 10, 6); box(g, "#ffb92e", x + w - 27, y + h + 6, 5, 6); box(g, "#ffd66b", x + w - 29, y + h, 3, 4)
        signTag(g, x + 12, y + 10, who, bg: tint, fg: readable(on: tint), line: inkC, mono: false)
        signWords(g, x + 12, y + 34, lines, theme: theme, color: color("#2a1a10"))
    }
}

/// The retired Boombox home, now at the Flock Party beside the DJ: speakers thump with `pulse` (1 on the beat), its
/// tape spins and notes float off while `on`. 48 x 70 points from its top-left.
func drawBoombox(_ ctx: CGContext, x: CGFloat, y: CGFloat, pulse: CGFloat, on: Bool, t: Double) {
    let s = Squares(ctx: ctx, ox: x, oy: y - 4), tt = CGFloat(t), beat = on ? pulse : 0
    s.px(19, 3, ink, 0.5, 8); s.px(18.75, 2.5, "#c8d0dc", 1, 1)
    s.px(5, 7, ink, 14, 1.5); s.px(5, 7, ink, 1.5, 5); s.px(17.5, 7, ink, 1.5, 5); s.px(5.5, 7.5, "#3d3352", 13, 0.5)
    s.px(0.5, 12, ink, 23, 22); s.px(1, 12.5, "#3a3550", 22, 21); s.px(1, 12.5, "#57506f", 22, 0.75); s.px(1, 32.5, "#2a2638", 22, 1)
    for sx: CGFloat in [5.5, 18.5] {
        disc(s, sx, 22, 3.5 + beat * 0.5, "#15111f", "#6c7586")
        disc(s, sx, 22, 1.2 + beat * 0.3, "#9aa4b4", "#15111f")
    }
    s.px(9, 18, ink, 6, 7); s.px(9.5, 18.5, "#d8d2c2", 5, 6); s.px(9.5, 18.5, "#ffb92e", 5, 1.25)
    for rx: CGFloat in [10.75, 13.25] {
        let a = on ? tt / 120 : 0
        s.px(rx - 0.75, 21, ink, 1.5, 1.5); s.px(rx - 0.25 + cos(a) * 0.5, 21.25 + sin(a) * 0.5, "#ffffff", 0.5, 0.5)
    }
    s.px(10, 23.5, "#8a7f6a", 4, 0.5)
    s.px(8, 13.5, ink, 8, 3.5); s.px(8.5, 14, "#0d1a14", 7, 2.5)
    for k in 0..<6 {
        let hgt = on ? 0.5 + abs(sin(tt / 180 + CGFloat(k) * 1.3)) * 2 : 0.5
        s.px(8.75 + CGFloat(k) * 1.15, 16.5 - hgt, "#5cf2a6", 0.75, hgt)
    }
    s.px(6, 27.5, ink, 12, 2.5); s.px(6.5, 28, "#ffd23f", 11, 1.5); letters(s, "MY FLOCK", 6.5, 28.2, 11, ink, dot: 0.25)
    for k in 0..<4 { s.px(7.5 + CGFloat(k) * 2.5, 10.5, k == 1 && on ? "#ff5252" : "#9aa4b4", 1.5, 1.5) }
    s.px(2, 34, ink, 3, 1.5); s.px(19, 34, ink, 3, 1.5)
    if on {
        for k in 0..<2 {
            let p = frac(tt / 1400 + CGFloat(k) / 2)
            s.pa(22 + p * 2 + CGFloat(k) * 0.5, 14 - p * 10, rgba(255, 210, 63, 1 - p), 1, 1.5)
            s.pa(22.5 + p * 2 + CGFloat(k) * 0.5, 12.5 - p * 10, rgba(255, 210, 63, 1 - p), 1, 0.5)
        }
    }
}

/// White letters on a dark tag, dark letters on a light one (a pale bird's tag would hide white words).
func readable(on c: NSColor) -> NSColor {
    guard let rgb = c.usingColorSpace(.sRGB) else { return .white }
    func lin(_ v: CGFloat) -> CGFloat { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
    let l = 0.2126 * lin(rgb.redComponent) + 0.7152 * lin(rgb.greenComponent) + 0.0722 * lin(rgb.blueComponent)
    // White wins when it gives at least the contrast the dark ink would.
    return (1.05) / (l + 0.05) >= (l + 0.05) / 0.0617 ? .white : hexColor("#2a2433")
}

/// Where the words start inside a sign, from its left edge, in sign units (and the same on the right).
func signPad(_ theme: HomeTheme) -> CGFloat {
    switch theme.key { case "rocket": return 22; case "windmill", "treehouse": return 16; case "honey": return 12; default: return 14 }
}

/// A small picture of a home, for menus and the Perch window.
func homeImage(_ key: String, eggs: Int = 3) -> NSImage {
    NSImage(size: NSSize(width: houseWidth, height: houseHeight), flipped: true) { _ in
        guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
        ctx.setShouldAntialias(false)
        drawHouse(ctx, x: 0, y: 0, theme: homeTheme(key), state: HomeState(eggs: eggs, working: true, needs: false, t: 0))
        return true
    }
}

// ---- Each bird's label: who it is and a few words, on a little placard it holds up, matching the home ----

struct LabelLook {
    let bg: String, fg: String, stick: String, trim: String, name: String
    var mono = false
    var glow = false
}

func labelLook(_ theme: HomeTheme) -> LabelLook {
    switch theme.key {
    case "rocket": return LabelLook(bg: "#0d1a14", fg: "#5cf2a6", stick: "#6c7586", trim: "#2f7a55", name: "#9aa4b4", mono: true)
    case "lighthouse": return LabelLook(bg: "#1f3557", fg: "#f3f0e6", stick: "#8f6438", trim: "#e0b04a", name: "#e0b04a")
    case "ufo": return LabelLook(bg: "#0f2238", fg: "#e8f9ff", stick: "#9fe3f7", trim: "#9fe3f7", name: "#9fe3f7", glow: true)
    case "balloon": return LabelLook(bg: "#fff4dc", fg: "#2a2433", stick: "#7a5a3a", trim: "#ff7a59", name: "#c2452a")
    case "windmill": return LabelLook(bg: "#fbf8f1", fg: "#1f3557", stick: "#8a5a30", trim: "#2f5f9a", name: "#2f5f9a")
    case "treehouse": return LabelLook(bg: "#f3e6c8", fg: "#2a1a10", stick: "#6d4a2a", trim: "#5e9e52", name: "#3f6b34")
    default: return LabelLook(bg: "#c8914f", fg: "#2a1a10", stick: "#8f5a32", trim: "#e2b273", name: "#5a3216")
    }
}

/// What a label is calling out: a bird that needs you (red), one that just finished (green), one out of juice (slate).
enum LabelFlag { case none, needs, done, out }

private func labelFonts(_ look: LabelLook) -> (NSFont, NSFont) {
    (NSFont.systemFont(ofSize: 7.5, weight: .heavy),
     look.mono ? NSFont.monospacedSystemFont(ofSize: 10, weight: .semibold) : NSFont.systemFont(ofSize: 10.5, weight: .bold))
}

/// How wide a label is, in points.
func labelWidth(name: String, text: String, look: LabelLook, battery: Bool) -> CGFloat {
    let (nf, tf) = labelFonts(look)
    let nw = (name.uppercased() as NSString).size(withAttributes: [.font: nf, .kern: 0.4]).width + (battery ? 14 : 0)
    let tw = (text as NSString).size(withAttributes: [.font: tf]).width
    return ceil(max(nw, tw)) + 14
}

let labelHeight: CGFloat = 26

/// Draws a label held up over a bird: the board's bottom at `bottom`, its stick down to `head`, centred on `x`.
/// `battery` (0 to 100, used) adds a small battery by the name while your usage limit runs low.
func drawLabel(_ g: CGContext, x: CGFloat, bottom: CGFloat, head: CGFloat, name: String, text: String, look: LabelLook, flag: LabelFlag, battery: Double?) {
    let w = labelWidth(name: name, text: text, look: look, battery: battery != nil), h = labelHeight
    let x0 = (x - w / 2).rounded(), y0 = (bottom - h).rounded()
    let bg: String
    switch flag { case .needs: bg = "#e5483d"; case .done: bg = "#23955a"; case .out: bg = "#5b5470"; case .none: bg = look.bg }
    let fg = flag == .none ? color(look.fg) : NSColor.white
    // The stick, then the board with a lit top edge.
    box(g, ink, x - 2, y0 + h, 4, max(0, head - (y0 + h)) + 2)
    box(g, look.stick, x - 1, y0 + h, 2, max(0, head - (y0 + h)) + 1)
    box(g, ink, x0 - 1.5, y0 - 1.5, w + 3, h + 3)
    box(g, bg, x0, y0, w, h)
    boxA(g, flag == .none ? color(look.trim) : NSColor.white.withAlphaComponent(0.3), x0, y0, w, 1.5)
    let (nf, tf) = labelFonts(look)
    var nameAttrs: [NSAttributedString.Key: Any] = [.font: nf, .kern: 0.4, .foregroundColor: flag == .none ? color(look.name) : NSColor.white.withAlphaComponent(0.85)]
    var textAttrs: [NSAttributedString.Key: Any] = [.font: tf, .foregroundColor: fg]
    if look.glow && flag == .none {
        let sh = NSShadow(); sh.shadowColor = color("#4fd0ff"); sh.shadowBlurRadius = 4; sh.shadowOffset = .zero
        nameAttrs[.shadow] = sh; textAttrs[.shadow] = sh
    }
    let upper = name.uppercased()
    (upper as NSString).draw(at: CGPoint(x: x0 + 7, y: y0 + 2.5), withAttributes: nameAttrs)
    (text as NSString).draw(at: CGPoint(x: x0 + 7, y: y0 + 10.5), withAttributes: textAttrs)
    if let used = battery {
        // A tiny battery: what's left of the limit, red when nearly empty.
        let bx = x0 + 7 + ceil((upper as NSString).size(withAttributes: [.font: nf, .kern: 0.4]).width) + 4, by = y0 + 3.5
        box(g, ink, bx, by, 9, 5); box(g, ink, bx + 9, by + 1.5, 1.5, 2)
        boxA(g, NSColor.white, bx + 1, by + 1, 7, 3)
        let left = CGFloat(max(0, 100 - used) / 100) * 7
        box(g, used >= 95 ? "#e5483d" : "#f2b630", bx + 1, by + 1, max(1, left), 3)
    }
}

/// The rolled-up sign: a little roller on two cords under the perch, ready to roll down when there's something to read.
func drawRoller(_ g: CGContext, x: CGFloat, y: CGFloat, w: CGFloat, theme: HomeTheme, tab: Bool) {
    let look = labelLook(theme)
    box(g, ink, x - 2, y - 1, w + 4, 7)
    box(g, look.bg == "#fbf8f1" || look.bg == "#fff4dc" || look.bg == "#f3e6c8" ? look.trim : look.bg, x, y, w, 4)
    boxA(g, NSColor.white.withAlphaComponent(0.3), x, y, w, 1.5)
    box(g, ink, x - 5, y - 2, 3.5, 9); box(g, ink, x + w + 1.5, y - 2, 3.5, 9)
    if tab { box(g, look.trim, x + w / 2 - 3, y + 6, 6, 4); box(g, ink, x + w / 2 - 0.75, y + 10, 1.5, 3) }
}
