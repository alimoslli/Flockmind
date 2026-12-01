import AppKit
import ApplicationServices

// Which chat is open. READ ONLY, and nothing leaves this Mac.
// With the Mac's Accessibility permission, Perch can see which app is in front and, for AI apps only,
// the name of the open chat and whether it is working. For any other app it looks at nothing but the name.

struct FrontChat {
    var app: String
    var bundleId: String
    var isAIApp: Bool
    /// The open chat's name. Empty when the app is in front but no chat could be told apart.
    var title: String
    /// What tells this chat from every other: the app and the chat's own address or name.
    var key: String
    var looksBusy: Bool

    // What Perch read to work that out, kept so it can be checked by eye.
    var windowTitle = ""
    var pageTitle = ""
    var pagePath = ""
    var links: [(title: String, path: String)] = []
    var bottom: [String] = []
    var hasStop = false
}

final class FrontWatcher {
    private var opened = Set<pid_t>()

    var isAllowed: Bool { AXIsProcessTrusted() }

    /// Shows the Mac's own question, which sends you to System Settings to switch Perch on.
    func ask() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    private func isAI(name: String, bundleId: String) -> Bool {
        let both = (name + " " + bundleId).lowercased()
        return ["claude", "anthropic", "chatgpt", "openai", "codex", "cursor", "windsurf", "gemini", "copilot"].contains { both.contains($0) }
    }

    private func attribute(_ element: AXUIElement, _ name: String) -> AnyObject? {
        var value: AnyObject?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    private func text(_ element: AXUIElement, _ name: String) -> String {
        ((attribute(element, name) as? String) ?? "").replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
    }

    private func label(_ element: AXUIElement) -> String {
        let title = text(element, kAXTitleAttribute as String)
        return title.isEmpty ? text(element, kAXDescriptionAttribute as String) : title
    }

    /// The part of a page address after the site's name, such as "/chat/1234".
    private func path(_ element: AXUIElement) -> String {
        guard let value = attribute(element, "AXURL") else { return "" }
        if let url = value as? URL { return url.path }
        if let string = value as? String, let url = URL(string: string) { return url.path }
        return ""
    }

    /// What is in front right now, or nil when Perch isn't allowed to look or Perch itself is in front.
    func read() -> FrontChat? {
        guard isAllowed, let app = NSWorkspace.shared.frontmostApplication else { return nil }
        if app.processIdentifier == ProcessInfo.processInfo.processIdentifier { return nil }
        let name = app.localizedName ?? "An app"
        let bundleId = app.bundleIdentifier ?? ""
        let ai = isAI(name: name, bundleId: bundleId)
        var chat = FrontChat(app: name, bundleId: bundleId, isAIApp: ai, title: "", key: "", looksBusy: false)
        guard ai else { return chat }

        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.4)
        // Apps built like web pages keep their contents hidden from the Mac until asked once.
        if !opened.contains(app.processIdentifier) {
            opened.insert(app.processIdentifier)
            AXUIElementSetAttributeValue(element, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        }
        guard let windowValue = attribute(element, kAXFocusedWindowAttribute as String) else { return chat }
        let window = windowValue as! AXUIElement
        chat.windowTitle = text(window, kAXTitleAttribute as String)

        var origin = CGPoint.zero
        var size = CGSize.zero
        if let value = attribute(window, kAXPositionAttribute as String) { AXValueGetValue(value as! AXValue, .cgPoint, &origin) }
        if let value = attribute(window, kAXSizeAttribute as String) { AXValueGetValue(value as! AXValue, .cgSize, &size) }
        let frame = CGRect(origin: origin, size: size)

        walk(window, into: &chat, budget: 0.9)
        if frame.width > 200 && frame.height > 200 { probeBottom(element, frame: frame, into: &chat) }

        // The chat's name: the side list's entry for this page, else the page's own name, else the window's.
        let appWords = Set([name.lowercased(), "claude", "chatgpt", "codex", "cursor", "new chat", "new session", ""])
        var title = ""
        if !chat.pagePath.isEmpty, let match = chat.links.first(where: { $0.path == chat.pagePath && !$0.title.isEmpty }) { title = match.title }
        if title.isEmpty { title = cleaned(chat.pageTitle) }
        if appWords.contains(title.lowercased()) { title = cleaned(chat.windowTitle) }
        if appWords.contains(title.lowercased()) { title = "" }
        chat.title = title
        let ownPath = chat.pagePath.split(separator: "/").count >= 2 ? chat.pagePath : ""
        chat.key = title.isEmpty && ownPath.isEmpty ? "" : "front:\(name):\(ownPath.isEmpty ? title : ownPath)"

        let busyWords = ["thinking", "working", "pondering", "running", "generating", "searching", "reading", "writing", "analyzing"]
        chat.looksBusy = chat.hasStop || chat.bottom.contains { line in
            let low = line.lowercased()
            if low.hasPrefix("[button]") { return false }
            return low.contains("to interrupt") || (low.count < 40 && busyWords.contains { low.hasPrefix($0) })
        }
        return chat
    }

    /// "My chat - Claude" becomes "My chat".
    private func cleaned(_ title: String) -> String {
        var out = title
        for tail in [" - Claude", " | Claude", " – Claude", " — Claude", " - ChatGPT", " | ChatGPT", " – ChatGPT"] where out.hasSuffix(tail) {
            out = String(out.dropLast(tail.count))
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    /// Walks the window top to bottom for the page it shows and the links beside it, within a time limit.
    private func walk(_ root: AXUIElement, into chat: inout FrontChat, budget: TimeInterval) {
        var stack: [AXUIElement] = [root]
        var visited = 0
        let started = Date()
        while let element = stack.popLast(), visited < 6000, Date().timeIntervalSince(started) < budget {
            visited += 1
            let role = text(element, kAXRoleAttribute as String)
            if role == "AXWebArea" {
                let title = text(element, kAXTitleAttribute as String)
                let where_ = path(element)
                if chat.pageTitle.isEmpty || (!where_.isEmpty && chat.pagePath.isEmpty) {
                    if !title.isEmpty { chat.pageTitle = title }
                    if !where_.isEmpty { chat.pagePath = where_ }
                }
            } else if role == "AXLink" && chat.links.count < 80 {
                var name = label(element)
                if name.isEmpty, let children = attribute(element, kAXChildrenAttribute as String) as? [AXUIElement] {
                    for child in children.prefix(4) {
                        let value = text(child, kAXValueAttribute as String)
                        if !value.isEmpty { name = value; break }
                        let title = label(child)
                        if !title.isEmpty { name = title; break }
                    }
                }
                let where_ = path(element)
                if !name.isEmpty && name.count <= 90 && !where_.isEmpty { chat.links.append((title: name, path: where_)) }
            }
            if let children = attribute(element, kAXChildrenAttribute as String) as? [AXUIElement] {
                stack.append(contentsOf: children.reversed())
            }
        }
    }

    /// Looks at what sits along the bottom of the window, where chat apps keep the box you type in:
    /// a "stop" button or a "Thinking" line there means the agent is working.
    private func probeBottom(_ app: AXUIElement, frame: CGRect, into chat: inout FrontChat) {
        var seen = Set<String>()
        func note(_ element: AXUIElement) {
            let role = text(element, kAXRoleAttribute as String)
            if role == (kAXButtonRole as String) {
                let name = label(element)
                guard !name.isEmpty, name.count <= 60 else { return }
                let low = name.lowercased()
                if low.contains("stop") || low.contains("interrupt") || low.contains("cancel response") { chat.hasStop = true }
                if seen.insert("[button] " + name).inserted { chat.bottom.append("[button] " + name) }
            } else if role == (kAXStaticTextRole as String) {
                let value = text(element, kAXValueAttribute as String)
                if value.count >= 2 && value.count <= 80 && seen.insert(value).inserted { chat.bottom.append(value) }
            }
        }
        for up in [26, 56, 90, 124, 160] as [CGFloat] {
            for across in [0.30, 0.45, 0.60, 0.75, 0.88, 0.96] as [CGFloat] {
                var found: AXUIElement?
                let x = Float(frame.minX + frame.width * across)
                let y = Float(frame.maxY - up)
                guard AXUIElementCopyElementAtPosition(app, x, y, &found) == .success, var current = found else { continue }
                for _ in 0..<4 {
                    note(current)
                    if let children = attribute(current, kAXChildrenAttribute as String) as? [AXUIElement] {
                        for child in children.prefix(24) { note(child) }
                    }
                    guard let parent = attribute(current, kAXParentAttribute as String) else { break }
                    current = parent as! AXUIElement
                }
                if chat.bottom.count > 60 { return }
            }
        }
    }
}
