import AppKit

// The flock's home on the edge of your screen, and its perch. Five homes to choose from, each drawn on a grid of
// 2-point squares with the birds' own dark outline, and each one reacting to what your agents are doing.
// The same drawings as the preview page, square for square.

struct HomeTheme {
    let key: String
    let name: String
    let note: String
    /// The perch's colors: base, light, shade.
    let dowel: (String, String, String)
}

let homeThemes: [HomeTheme] = [
    HomeTheme(key: "honey", name: "Honey wood", note: "A warm wooden birdhouse", dowel: ("#c98d4f", "#e9b57b", "#9c6a34")),
    HomeTheme(key: "rocket", name: "Rocket", note: "Its engine burns while a chat works", dowel: ("#9aa4b4", "#c8d0dc", "#6c7586")),
    HomeTheme(key: "arcade", name: "Arcade", note: "The screen counts what got done", dowel: ("#3d3352", "#5d4f7a", "#2a2433")),
    HomeTheme(key: "mailbox", name: "Mailbox", note: "The flag goes up when a task is done", dowel: ("#7d8794", "#a9b2be", "#5a636e")),
    HomeTheme(key: "lighthouse", name: "Lighthouse", note: "Its lamp sweeps when a chat needs you", dowel: ("#c98d4f", "#e9b57b", "#9c6a34")),
]

func homeTheme(_ key: String) -> HomeTheme { homeThemes.first { $0.key == key } ?? homeThemes[0] }

/// What a home reacts to.
struct HomeState {
    var eggs = 0
    var working = false
    var needs = false
    /// Milliseconds, for the flame, the flag and the lamp.
    var t: Double = 0
}

/// The house is 48 points wide and 78 tall; the perch comes out of its front 56 points down.
let houseWidth: CGFloat = 48
let houseHeight: CGFloat = 78
let perchDrop: CGFloat = 56

private var colorCache: [String: NSColor] = [:]
private func color(_ hex: String) -> NSColor {
    if let known = colorCache[hex] { return known }
    let made = hexColor(hex)
    colorCache[hex] = made
    return made
}

/// Paints 2-point squares, from a top-left origin, in a flipped context.
struct Squares {
    let ctx: CGContext
    let ox: CGFloat
    let oy: CGFloat
    let size: CGFloat = 2

    func px(_ x: CGFloat, _ y: CGFloat, _ hex: String, _ w: CGFloat = 1, _ h: CGFloat = 1) {
        ctx.setFillColor(color(hex).cgColor)
        ctx.fill(CGRect(x: ox + x * size, y: oy + y * size, width: w * size, height: h * size))
    }
}

private let ink = "#2a2433"

private let pixelFont: [Character: [String]] = [
    "M": ["#...#", "##.##", "#.#.#", "#...#", "#...#"], "Y": ["#.#", "#.#", ".#.", ".#.", ".#."], "F": ["###", "#..", "##.", "#..", "#.."],
    "L": ["#..", "#..", "#..", "#..", "###"], "O": ["###", "#.#", "#.#", "#.#", "###"], "C": ["###", "#..", "#..", "#..", "###"],
    "K": ["#.#", "#.#", "##.", "#.#", "#.#"], " ": ["..", "..", "..", "..", ".."],
    "0": ["###", "#.#", "#.#", "#.#", "###"], "1": [".#.", "##.", ".#.", ".#.", "###"], "2": ["###", "..#", "###", "#..", "###"], "3": ["###", "..#", ".##", "..#", "###"],
    "4": ["#.#", "#.#", "###", "..#", "..#"], "5": ["###", "#..", "###", "..#", "###"], "6": ["###", "#..", "###", "#.#", "###"], "7": ["###", "..#", ".#.", ".#.", ".#."],
    "8": ["###", "#.#", "###", "#.#", "###"], "9": ["###", "#.#", "###", "..#", "###"],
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

private func block(_ s: Squares, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ base: String, _ hi: String, _ lo: String) {
    s.px(x, y, ink, w, h); s.px(x + 1, y + 1, base, w - 2, h - 2); s.px(x + 1, y + 1, hi, 1, h - 2); s.px(x + w - 3, y + 1, lo, 2, h - 2)
}

private func disc(_ s: Squares, _ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat, _ fill: String, _ ring: String, _ ringFill: String?, _ lower: String?) {
    let reach = Int(r) + 2
    for y in -reach...reach {
        for x in -reach...reach {
            let d = hypot(CGFloat(x) + 0.5, CGFloat(y) + 0.5)
            if d <= r { s.px(cx + CGFloat(x), cy + CGFloat(y), lower != nil && y >= 1 ? lower! : fill) }
            else if let rf = ringFill, d <= r + 1.1 { s.px(cx + CGFloat(x), cy + CGFloat(y), rf) }
            else if d <= r + (ringFill != nil ? 2 : 1) { s.px(cx + CGFloat(x), cy + CGFloat(y), ring) }
        }
    }
}

private func egg(_ s: Squares, _ x: CGFloat, _ y: CGFloat) {
    s.px(x + 1, y, ink, 2, 1); s.px(x, y + 1, ink, 1, 2); s.px(x + 3, y + 1, ink, 1, 2); s.px(x + 1, y + 1, "#fbf1dc", 2, 2); s.px(x + 1, y + 1, "#ffffff", 1, 1); s.px(x + 1, y + 3, ink, 2, 1)
}

/// Draws the perch: from (x, y) top-left, `length` points long, with a stepped round tip at its left end.
func drawPerch(_ ctx: CGContext, x: CGFloat, y: CGFloat, length: CGFloat, theme: HomeTheme) {
    let s = Squares(ctx: ctx, ox: x, oy: y)
    let pe = length / 2 + 2
    guard pe > 3 else { return }
    let (base, hi, lo) = theme.dowel
    s.px(2, 0, ink, pe - 2, 1); s.px(2, 3, ink, pe - 2, 1)
    s.px(2, 1, hi, pe - 2, 1); s.px(2, 2, lo, pe - 2, 1)
    var bx: CGFloat = 6
    while bx < pe - 1 { s.px(bx, 1, base, 2, 1); bx += 7 }
    s.px(0, 1, ink, 1, 2); s.px(1, 0, ink, 1, 1); s.px(1, 3, ink, 1, 1); s.px(1, 1, hi, 1, 1); s.px(1, 2, lo, 1, 1)
}

/// Draws a home with its top-left at (x, y): 48 x 78 points.
func drawHouse(_ ctx: CGContext, x: CGFloat, y: CGFloat, theme: HomeTheme, state st: HomeState) {
    let s = Squares(ctx: ctx, ox: x, oy: y)
    // In squares: the house is 24 wide; its middle is 12.
    let hx: CGFloat = 0, W: CGFloat = 24, cx: CGFloat = 12
    switch theme.key {
    case "rocket": drawRocket(s, hx, W, cx, st)
    case "arcade": drawArcade(s, hx, W, st)
    case "mailbox": drawMailbox(s, hx, W, cx, st)
    case "lighthouse": drawLighthouse(s, W, cx, st)
    default: drawHoney(s, hx, W, cx, st)
    }
}

/// Where eggs go in, from the house's top-left, in points.
func houseDoor(_ theme: HomeTheme) -> CGPoint {
    switch theme.key {
    case "rocket": return CGPoint(x: 24, y: 30)
    case "arcade": return CGPoint(x: 24, y: 56)
    case "mailbox": return CGPoint(x: 26, y: 26)
    case "lighthouse": return CGPoint(x: 24, y: 32)
    default: return CGPoint(x: 24, y: 34)
    }
}

private func drawHoney(_ s: Squares, _ hx: CGFloat, _ W: CGFloat, _ cx: CGFloat, _ st: HomeState) {
    let wx = hx + 1, wr = W - 1
    s.px(wx, 10, ink, wr - wx + 1, 27)
    let tones = ["#d8a262", "#c8914f", "#e2b273", "#cf9858"]
    var x = wx + 1
    while x < wr {
        let board = Int((x - wx - 1) / 4), edge = Int(x - wx - 1) % 4
        s.px(x, 11, tones[board % 4], 1, 25)
        if edge == 0 { s.px(x, 11, "#efc88f", 1, 25) }
        if edge == 3 { s.px(x, 11, "#a8733c", 1, 25) }
        x += 1
    }
    s.px(wx + 1, 11, "#8f5f2e", wr - wx - 1, 1)
    s.px(wx - 1, 36, ink, wr - wx + 3, 2); s.px(wx, 36, "#a8733c", wr - wx + 1, 1)
    let slate = ["#5d6a80", "#4b5566", "#3b4352"]
    for y in 0...10 {
        let half = min(14, 1 + CGFloat(y) * 1.3)
        let x1 = (cx - half).rounded(), x2 = min(W, (cx + half).rounded())
        s.px(x1, CGFloat(y), ink, x2 - x1, 1)
        if y >= 1 && y <= 9 && x2 - x1 > 2 {
            s.px(x1 + 1, CGFloat(y), slate[(y / 3) % 3], x2 - x1 - 2, 1)
            s.px(x1 + 1, CGFloat(y), "#7d8aa0", 1, 1)
            if y % 3 == 2 { s.px(x1 + 1, CGFloat(y), "#323946", x2 - x1 - 2, 1) }
        }
    }
    disc(s, cx, 17, 3, "#2a2433", ink, "#fff1d6", "#3e3550")
    if st.eggs > 0 { egg(s, cx - 2, 17) }
    s.px(wx + 2, 24, ink, wr - wx - 3, 6); s.px(wx + 3, 25, "#fff8ea", wr - wx - 5, 4); s.px(wx + 3, 28, "#e8d9bd", wr - wx - 5, 1)
    letters(s, "MY FLOCK", wx + 3, 25.5, wr - wx - 5, ink)
}

private func drawRocket(_ s: Squares, _ hx: CGFloat, _ W: CGFloat, _ cx: CGFloat, _ st: HomeState) {
    let x0 = hx + 3, x1 = W - 3, c = cx
    for y in 0...9 {
        let half = CGFloat(min(9, 1 + y))
        s.px(c - half, CGFloat(y), ink, half * 2, 1)
        if y >= 1 { s.px(c - half + 1, CGFloat(y), y < 4 ? "#e85a4f" : "#f2f4f7", half * 2 - 2, 1); s.px(c - half + 1, CGFloat(y), y < 4 ? "#ff8a7f" : "#ffffff", 1, 1) }
    }
    block(s, x0, 9, x1 - x0, 22, "#e4e8ee", "#ffffff", "#b8c0cc")
    s.px(x0 + 1, 21, "#e85a4f", x1 - x0 - 2, 2)
    for i in 0..<6 {
        let step = CGFloat(i / 2)
        s.px(x0 - 1 - step, 25 + CGFloat(i), ink); s.px(x0 - step, 25 + CGFloat(i), "#e85a4f", step + 1, 1)
        s.px(x1 + step, 25 + CGFloat(i), ink); s.px(x1, 25 + CGFloat(i), "#c8473d", step, 1)
    }
    s.px(x0 - 3, 31, ink, 4, 1); s.px(x1 - 1, 31, ink, 4, 1)
    disc(s, c, 15, 3, "#2a2433", ink, "#9aa4b4", "#3e3550")
    if st.eggs > 0 { egg(s, c - 2, 15) }
    s.px(x0, 24, ink, x1 - x0, 5); s.px(x0 + 1, 25, "#2a2433", x1 - x0 - 2, 3)
    letters(s, "MY FLOCK", x0 + 1, 25.2, x1 - x0 - 2, "#f2f4f7")
    s.px(c - 4, 31, ink, 8, 2); s.px(c - 3, 31, "#6c7586", 6, 1)
    if st.working {
        let f = Int(st.t / 120) % 3
        s.px(c - 3, 33, "#ffcf3f", 6, 1)
        s.px(c - 2, 34, "#ff9a2e", 4, f == 1 ? 2 : 1)
        s.px(c - 1, f == 1 ? 36 : 35, "#ff5236", 2, f == 2 ? 2 : 1)
    } else { s.px(c - 2, 33, "#c8d0dc", 4, 1) }
}

private func drawArcade(_ s: Squares, _ hx: CGFloat, _ W: CGFloat, _ st: HomeState) {
    let x0 = hx + 2, x1 = W - 1, w = x1 - x0
    block(s, x0, 0, w, 8, "#3d3352", "#5d4f7a", "#2a2433")
    s.px(x0 + 2, 2, Int(st.t / 600) % 2 == 1 ? "#ffd23f" : "#ffb21f", w - 4, 4)
    letters(s, "MY FLOCK", x0 + 2, 2.6, w - 4, "#2a2433")
    block(s, x0, 7, w, 30, "#5b3fa0", "#7d5fce", "#3f2a75")
    s.px(x0 + 2, 9, ink, w - 4, 10); s.px(x0 + 3, 10, "#0f1a2e", w - 6, 8)
    var ly: CGFloat = 10
    while ly < 18 { s.px(x0 + 3, ly, "#142441", w - 6, 1); ly += 2 }
    letters(s, String(min(st.eggs, 99)), x0 + 3, 12, w - 6, "#5cf2a6", dot: 1)
    s.px(x0 + 1, 20, "#2a2433", w - 2, 3); s.px(x0 + 1, 20, "#4a3d6b", w - 2, 1)
    s.px(x0 + 5, 18, ink, 1, 2); s.px(x0 + 4, 17, "#e85a4f", 3, 2)
    s.px(x1 - 8, 21, "#ffd23f", 2, 1); s.px(x1 - 5, 21, "#5cf2a6", 2, 1)
    let mid = (x0 + w / 2).rounded()
    s.px(mid - 2, 26, ink, 4, 5); s.px(mid - 1, 27, "#ffd23f", 2, 3)
    s.px(x0 - 1, 36, ink, w + 2, 2)
}

private func drawMailbox(_ s: Squares, _ hx: CGFloat, _ W: CGFloat, _ cx: CGFloat, _ st: HomeState) {
    let x0 = hx + 2, x1 = W - 1, w = x1 - x0
    for y in 2...8 {
        let inset = CGFloat(max(0, 5 - y))
        s.px(x0 + inset, CGFloat(y), ink, w - inset * 2, 1)
        if y > 2 { s.px(x0 + inset + 1, CGFloat(y), "#3f7fd1", w - inset * 2 - 2, 1); s.px(x0 + inset + 1, CGFloat(y), "#6aa4ea", 1, 1) }
    }
    block(s, x0, 8, w, 16, "#3f7fd1", "#6aa4ea", "#2c5fa3")
    s.px(x0 + 3, 10, "#2c5fa3", w - 7, 11); s.px(x0 + 4, 12, ink, w - 9, 2); s.px(x0 + 4, 12, "#1c2a44", w - 9, 1)
    if st.eggs > 0 { egg(s, x0 + 6, 9) }
    letters(s, "MY FLOCK", x0 + 3, 17, w - 7, "#ffffff")
    let pc = cx.rounded()
    s.px(pc - 3, 24, ink, 6, 13); s.px(pc - 2, 24, "#7d8794", 4, 13); s.px(pc - 2, 24, "#a9b2be", 1, 13)
    s.px(pc - 6, 36, ink, 12, 2); s.px(pc - 5, 36, "#5a636e", 10, 1)
    if st.eggs > 0 {
        let wave = CGFloat(Int(st.t / 300) % 2)
        s.px(x1, 3, ink, 1, 9); s.px(x1 + 1, 3, ink, 4, 4); s.px(x1 + 1, 4, "#e85a4f", 3 + wave, 2)
    } else {
        s.px(x1 - 1, 12, ink, 5, 1); s.px(x1 + 3, 11, ink, 2, 3); s.px(x1 + 3, 12, "#e85a4f", 1, 1)
    }
}

private func drawLighthouse(_ s: Squares, _ W: CGFloat, _ cx: CGFloat, _ st: HomeState) {
    let c = cx.rounded()
    s.px(c - 4, 0, ink, 8, 1); s.px(c - 5, 1, ink, 10, 2); s.px(c - 4, 1, "#c8473d", 8, 1)
    s.px(c - 5, 3, ink, 10, 6)
    let lit = st.needs ? (Int(st.t / 200) % 2 == 1 ? "#fff3b0" : "#ffd23f") : "#ffe8a3"
    s.px(c - 4, 4, lit, 8, 4); s.px(c - 1, 4, ink, 1, 4); s.px(c + 2, 4, ink, 1, 4)
    s.px(c - 7, 9, ink, 14, 2); s.px(c - 6, 9, "#2a2433", 12, 1)
    if st.needs {
        // The beam sweeps out to the left (the screen's edge is on the right).
        let phase = (st.t / 900).truncatingRemainder(dividingBy: 1)
        let spread = CGFloat(Int(phase * 4))
        for i in 1...14 {
            let yy = 5 - ((CGFloat(i) * (spread - 1.5)) / 6).rounded(.down)
            s.ctx.setAlpha(max(0.3, 0.95 - CGFloat(i) * 0.045))
            s.px(c - 5 - CGFloat(i), yy - CGFloat(i / 5), "#ffe066", 1, 2 + CGFloat(i / 4))
            s.ctx.setAlpha(1)
        }
    }
    for y in 11...36 {
        let half = CGFloat(4 + (y - 11) / 6)
        let red = ((y - 11) / 5) % 2 == 0
        s.px(c - half - 1, CGFloat(y), ink, half * 2 + 2, 1)
        s.px(c - half, CGFloat(y), red ? "#e85a4f" : "#f7f3ea", half * 2, 1)
        s.px(c - half, CGFloat(y), red ? "#ff8a7f" : "#ffffff", 1, 1)
        s.px(c + half - 2, CGFloat(y), red ? "#b8473d" : "#d9d2c4", 2, 1)
    }
    s.px(c - 2, 31, ink, 4, 6); s.px(c - 1, 32, "#5a3a22", 2, 5)
    s.px(c - 2, 14, ink, 4, 4); s.px(c - 1, 15, "#2a2433", 2, 2)
    if st.eggs > 0 { s.px(c - 1, 15, "#fbf1dc", 2, 2); s.px(c - 1, 15, "#ffffff", 1, 1) }
    s.px(c - 10, 24, ink, 20, 5); s.px(c - 9, 25, "#f7f3ea", 18, 3)
    letters(s, "MY FLOCK", c - 9, 25.2, 18, ink)
    s.px(c - 10, 36, ink, 20, 2); s.px(c - 9, 36, "#6c7586", 18, 1)
    _ = W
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
