import AppKit

// What opens when you click the bird: every chat as its own bird, alive, with its name and what it is doing.
// Click a chat to put it on the branch. "Open" takes you to it. Perch still only looks: nothing is sent to an agent.

/// One chat in the flock panel.
struct FlockRow {
    var id: String
    /// Which group it sits in: "Needs you", "Working now", "Used today", "Earlier this week".
    var section: String
    var kind: String
    var mood: Mood
    var name: String
    /// What it is doing, in a few words ("Changing auth.ts · 4 min", "Needs your OK", "Done").
    var line: String
    /// What its helpers are out doing.
    var jobs: [String]
    var eggs: Int
    var helpers: Int
    var needsYou: Bool
    var working: Bool
    /// The bird on the branch stands for this chat now.
    var onBranch: Bool
}

final class FlockView: NSView {
    var rows: [FlockRow] = [] { didSet { resize(); needsDisplay = true } }
    var header = ""
    var tick = 0 { didSet { needsDisplay = true } }
    var onPick: ((String) -> Void)?
    var onOpen: ((String) -> Void)?
    var onFollowFront: (() -> Void)?
    var onCenter: (() -> Void)?
    /// Says why Perch can't tell which chat is open, with a fix ("" when all is well).
    var accessNote = ""
    var onFixAccess: (() -> Void)?
    /// Right-click a chat to give it a name.
    var onRename: ((String) -> Void)?

    static let width: CGFloat = 380
    static let rowHeight: CGFloat = 70
    static let headerHeight: CGFloat = 46
    static let maxRows = 8

    private var rowRects: [(NSRect, String)] = []
    private var openRects: [(NSRect, String)] = []
    private var followRect = NSRect.zero
    private var centerRect = NSRect.zero
    private var fixRect = NSRect.zero
    private var hover: NSPoint?

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    static let sectionHeight: CGFloat = 24

    static func height(rows: [FlockRow], note: Bool) -> CGFloat {
        let shown = Array(rows.prefix(maxRows))
        let groups = Set(shown.map { $0.section }).count
        let list = CGFloat(max(1, shown.count)) * rowHeight + CGFloat(groups) * sectionHeight
        return headerHeight + list + (note ? 62 : 0) + 68
    }

    private func resize() {
        let size = NSSize(width: FlockView.width, height: FlockView.height(rows: rows, note: !accessNote.isEmpty))
        if frame.size != size { setFrameSize(size) }
    }

    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseMoved(with event: NSEvent) { hover = convert(event.locationInWindow, from: nil); needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hover = nil; needsDisplay = true }

    override func mouseDown(with event: NSEvent) {}
    override func rightMouseDown(with event: NSEvent) {}

    override func rightMouseUp(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if let hit = rowRects.first(where: { $0.0.contains(p) }) { onRename?(hit.1) }
    }

    override func mouseUp(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if let hit = openRects.first(where: { $0.0.contains(p) }) { onOpen?(hit.1); return }
        if let hit = rowRects.first(where: { $0.0.contains(p) }) { onPick?(hit.1); return }
        if followRect.contains(p) { onFollowFront?(); return }
        if centerRect.contains(p) { onCenter?(); return }
        if fixRect.contains(p) { onFixAccess?() }
    }

    private let paper = hexColor("#fffdf5")
    private let ink = hexColor("#2a2010")
    private let soft = hexColor("#6f6656")
    private let amber = hexColor("#e8922a")
    private let green = hexColor("#2f8a5b")
    private let rowTint = hexColor("#f4eedf")
    private let wood = hexColor("#8a5a34")

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        rowRects = []; openRects = []
        followRect = .zero; centerRect = .zero; fixRect = .zero

        // The sheet.
        let sheet = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 14, yRadius: 14)
        paper.setFill(); sheet.fill()
        outlineColor.setStroke(); sheet.lineWidth = 2; sheet.stroke()

        let bold = NSFont.systemFont(ofSize: 14, weight: .bold)
        let name = NSFont.systemFont(ofSize: 13, weight: .semibold)
        let small = NSFont.systemFont(ofSize: 11.5, weight: .regular)
        let style = NSMutableParagraphStyle(); style.lineBreakMode = .byTruncatingTail

        (header as NSString).draw(in: NSRect(x: 16, y: 14, width: bounds.width - 32, height: 20),
                                  withAttributes: [.font: bold, .foregroundColor: ink, .paragraphStyle: style])

        var y = FlockView.headerHeight
        if rows.isEmpty {
            ("No chats used this week. Chats show up here once they report to Perch." as NSString)
                .draw(in: NSRect(x: 16, y: y + 10, width: bounds.width - 32, height: 50), withAttributes: [.font: small, .foregroundColor: soft])
            y += FlockView.rowHeight
        }
        var lastSection = ""
        for row in rows.prefix(FlockView.maxRows) {
            if row.section != lastSection {
                lastSection = row.section
                (row.section.uppercased() as NSString).draw(at: NSPoint(x: 18, y: y + 6),
                                                            withAttributes: [.font: NSFont.systemFont(ofSize: 10, weight: .bold), .foregroundColor: soft, .kern: 0.8])
                y += FlockView.sectionHeight
            }
            let rect = NSRect(x: 8, y: y, width: bounds.width - 16, height: FlockView.rowHeight - 6)
            rowRects.append((rect, row.id))
            let hovered = hover.map { rect.contains($0) } ?? false
            if row.onBranch || hovered {
                (row.onBranch ? rowTint : rowTint.withAlphaComponent(0.6)).setFill()
                NSBezierPath(roundedRect: rect, xRadius: 10, yRadius: 10).fill()
            }
            if row.needsYou && tick % 6 < 4 {
                amber.setStroke()
                let ring = NSBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 1), xRadius: 10, yRadius: 10)
                ring.lineWidth = 2; ring.stroke()
            }

            // The chat's own bird, alive: working, thinking, napping, with its eggs and helpers.
            ctx.saveGState()
            ctx.clip(to: NSRect(x: rect.minX + 4, y: rect.minY + 2, width: 118, height: rect.height - 4))
            ctx.translateBy(x: rect.minX + 2, y: rect.minY + 2)
            ctx.setShouldAntialias(false)
            drawScene(ctx, unit: 2, kind: row.kind, mood: row.mood, tick: tick, eggs: row.eggs, helpers: row.helpers)
            ctx.setShouldAntialias(true)
            ctx.restoreGState()

            let textX = rect.minX + 128
            let textW = rect.maxX - textX - 64
            (row.name as NSString).draw(in: NSRect(x: textX, y: rect.minY + 9, width: textW, height: 18),
                                        withAttributes: [.font: name, .foregroundColor: ink, .paragraphStyle: style])
            let lineColor = row.needsYou ? amber : (row.working ? green : soft)
            (row.line as NSString).draw(in: NSRect(x: textX, y: rect.minY + 28, width: textW, height: 16),
                                        withAttributes: [.font: small, .foregroundColor: lineColor, .paragraphStyle: style])
            var counts: [String] = []
            if row.eggs > 0 { counts.append(row.eggs == 1 ? "1 egg today" : "\(row.eggs) eggs today") }
            if row.helpers > 0 {
                if let job = row.jobs.first { counts.append(row.jobs.count > 1 ? "Helpers: \(job) +\(row.jobs.count - 1)" : "Helper: \(job)") }
                else { counts.append(row.helpers == 1 ? "1 helper out" : "\(row.helpers) helpers out") }
            }
            if !counts.isEmpty {
                (counts.joined(separator: " · ") as NSString).draw(in: NSRect(x: textX, y: rect.minY + 45, width: textW, height: 15),
                                                                   withAttributes: [.font: NSFont.systemFont(ofSize: 10.5), .foregroundColor: soft, .paragraphStyle: style])
            }

            // Open: goes to the chat.
            let open = NSRect(x: rect.maxX - 58, y: rect.midY - 13, width: 50, height: 26)
            openRects.append((open, row.id))
            outlineColor.setFill()
            NSBezierPath(roundedRect: open, xRadius: 7, yRadius: 7).fill()
            ("Open" as NSString).draw(at: NSPoint(x: open.minX + 10, y: open.minY + 5),
                                      withAttributes: [.font: NSFont.systemFont(ofSize: 11.5, weight: .bold), .foregroundColor: NSColor.white])
            y += FlockView.rowHeight
        }

        // When Perch can't see which chat is open, say why, with the one fix.
        if !accessNote.isEmpty {
            let box = NSRect(x: 12, y: y + 2, width: bounds.width - 24, height: 54)
            hexColor("#fff1dc").setFill()
            NSBezierPath(roundedRect: box, xRadius: 9, yRadius: 9).fill()
            (accessNote as NSString).draw(in: NSRect(x: box.minX + 10, y: box.minY + 7, width: box.width - 100, height: 42),
                                          withAttributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: ink])
            fixRect = NSRect(x: box.maxX - 82, y: box.midY - 13, width: 72, height: 26)
            amber.setFill()
            NSBezierPath(roundedRect: fixRect, xRadius: 7, yRadius: 7).fill()
            ("Fix it" as NSString).draw(at: NSPoint(x: fixRect.minX + 18, y: fixRect.minY + 5),
                                        withAttributes: [.font: NSFont.systemFont(ofSize: 11.5, weight: .bold), .foregroundColor: NSColor.white])
            y += 62
        }

        // Two quiet buttons at the bottom.
        let linkFont = NSFont.systemFont(ofSize: 12, weight: .semibold)
        ("Right-click a chat to name it" as NSString).draw(at: NSPoint(x: 16, y: bounds.height - 56),
                                                           withAttributes: [.font: NSFont.systemFont(ofSize: 10), .foregroundColor: soft])
        let follow = "Show the busiest chat" as NSString
        let followW = ceil(follow.size(withAttributes: [.font: linkFont]).width)
        followRect = NSRect(x: 16, y: bounds.height - 38, width: followW, height: 24)
        follow.draw(at: NSPoint(x: followRect.minX, y: followRect.minY + 4), withAttributes: [.font: linkFont, .foregroundColor: wood])
        let more = "Settings" as NSString
        let moreW = ceil(more.size(withAttributes: [.font: linkFont]).width)
        centerRect = NSRect(x: bounds.width - 16 - moreW, y: bounds.height - 38, width: moreW, height: 24)
        more.draw(at: NSPoint(x: centerRect.minX, y: centerRect.minY + 4), withAttributes: [.font: linkFont, .foregroundColor: wood])
    }
}

/// The panel itself: next to the bird, on top of everything, gone when you click anywhere else.
final class FlockPanel {
    let panel: NSPanel
    let view = FlockView(frame: NSRect(x: 0, y: 0, width: FlockView.width, height: 300))
    private var outside: Any?
    private var escape: Any?

    var isShown: Bool { panel.isVisible }

    init() {
        panel = NSPanel(contentRect: view.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = view
    }

    /// Shows it to the left of the bird's window, lined up with the bird.
    func show(beside bird: NSRect) {
        fit(beside: bird)
        panel.orderFrontRegardless()
        if outside == nil {
            outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in self?.hide() }
        }
        if escape == nil {
            escape = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                if event.keyCode == 53 { self?.hide(); return nil }
                return event
            }
        }
    }

    /// Keeps its size right as chats come and go.
    func fit(beside bird: NSRect) {
        let size = NSSize(width: FlockView.width, height: FlockView.height(rows: view.rows, note: !view.accessNote.isEmpty))
        guard let screen = NSScreen.main else { return }
        let area = screen.visibleFrame
        var origin = NSPoint(x: bird.minX - size.width + 24, y: bird.maxY - size.height)
        origin.y = min(max(origin.y, area.minY + 8), area.maxY - size.height - 8)
        origin.x = max(area.minX + 8, origin.x)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        view.frame = NSRect(origin: .zero, size: size)
    }

    func hide() {
        panel.orderOut(nil)
        if let outside = outside { NSEvent.removeMonitor(outside) }
        if let escape = escape { NSEvent.removeMonitor(escape) }
        outside = nil
        escape = nil
    }
}
