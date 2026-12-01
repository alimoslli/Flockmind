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
    /// A fingerprint of the words near the bottom of the chat, to notice when they are changing.
    var fingerprint = 0
    /// Whether those words have kept changing over the last few seconds: an answer is being written.
    var isChanging = false
    /// Whether this app is the one in front.
    var isFront = false
    /// The other chats named in the app's side list: their name and their own key.
    var listed: [(title: String, key: String)] = []
}

final class FrontWatcher {
    private var opened = Set<pid_t>()
    private var lastFingerprint: [String: Int] = [:]
    private var changes: [String: [Date]] = [:]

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

    /// The chat on screen in every AI app that is running, in front or not. Empty when Perch isn't allowed to look.
    func readAll() -> [FrontChat] {
        guard isAllowed else { return [] }
        let me = ProcessInfo.processInfo.processIdentifier
        let frontPid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        var out: [FrontChat] = []
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular && app.processIdentifier != me && !app.isTerminated {
            guard isAI(name: app.localizedName ?? "", bundleId: app.bundleIdentifier ?? "") else { continue }
            var chat = read(app)
            chat.isFront = app.processIdentifier == frontPid
            out.append(chat)
        }
        return out
    }

    private func read(_ app: NSRunningApplication) -> FrontChat {
        let name = app.localizedName ?? "An app"
        let bundleId = app.bundleIdentifier ?? ""
        var chat = FrontChat(app: name, bundleId: bundleId, isAIApp: true, title: "", key: "", looksBusy: false)

        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.4)
        // Apps built like web pages keep their contents hidden from the Mac until asked once.
        if !opened.contains(app.processIdentifier) {
            opened.insert(app.processIdentifier)
            AXUIElementSetAttributeValue(element, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        }
        // The window you last used in that app, or its main one when the app is behind others.
        var windowValue = attribute(element, kAXFocusedWindowAttribute as String) ?? attribute(element, kAXMainWindowAttribute as String)
        if windowValue == nil, let all = attribute(element, kAXWindowsAttribute as String) as? [AXUIElement], let first = all.first { windowValue = first }
        guard let found = windowValue else { return chat }
        let window = found as! AXUIElement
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

        // The side list: links to other chats of the same kind as this page (their address ends in a long id).
        let kind = chat.pagePath.split(separator: "/").first.map(String.init) ?? ""
        var known = Set<String>()
        for link in chat.links {
            let parts = link.path.split(separator: "/")
            guard parts.count >= 2, let last = parts.last, last.count >= 16, last.contains(where: { $0.isNumber }) else { continue }
            if !kind.isEmpty && String(parts[0]) != kind { continue }
            let key = "front:\(name):\(link.path)"
            if key != chat.key && known.insert(key).inserted { chat.listed.append((title: link.title, key: key)) }
        }

        let busyWords = ["thinking", "working", "pondering", "running", "generating", "searching", "reading", "writing", "analyzing"]
        let saysBusy = chat.bottom.contains { line in
            let low = line.lowercased()
            if low.hasPrefix("[button]") { return false }
            return low.contains("to interrupt") || (low.count < 40 && busyWords.contains { low.hasPrefix($0) })
        }
        // A third sign that needs no knowledge of the app: the words at the end of the chat keep changing,
        // as they do while an answer is written or a timer counts. Three changes in twelve seconds, the last one fresh.
        if !chat.key.isEmpty {
            let now = Date()
            if let before = lastFingerprint[chat.key], before != chat.fingerprint { changes[chat.key, default: []].append(now) }
            lastFingerprint[chat.key] = chat.fingerprint
            let recent = (changes[chat.key] ?? []).filter { now.timeIntervalSince($0) < 12 }
            changes[chat.key] = recent
            if let last = recent.last { chat.isChanging = recent.count >= 3 && now.timeIntervalSince(last) < 5 }
        }
        chat.looksBusy = chat.hasStop || saysBusy || chat.isChanging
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

    /// Looks at what sits along the bottom of the window, where chat apps keep the box you type in and the end
    /// of the conversation: a "stop" button or a "Thinking" line there means the agent is working.
    private func probeBottom(_ app: AXUIElement, frame: CGRect, into chat: inout FrontChat) {
        var seen = Set<String>()
        var hasher = Hasher()
        func note(_ element: AXUIElement, counts: Bool) {
            let role = text(element, kAXRoleAttribute as String)
            if role == (kAXButtonRole as String) {
                let name = label(element)
                guard !name.isEmpty, name.count <= 60 else { return }
                let low = name.lowercased()
                if low.contains("stop") || low.contains("interrupt") || low.contains("cancel response") { chat.hasStop = true }
                if seen.insert("[button] " + name).inserted && chat.bottom.count < 60 { chat.bottom.append("[button] " + name) }
            } else if role == (kAXStaticTextRole as String) {
                let value = text(element, kAXValueAttribute as String)
                guard value.count >= 2 else { return }
                // What you are typing yourself must not look like the agent writing.
                if counts { hasher.combine(String(value.prefix(600))) }
                if value.count <= 80 && seen.insert(value).inserted && chat.bottom.count < 60 { chat.bottom.append(value) }
            }
        }
        let typingRoles: Set<String> = ["AXTextArea", "AXTextField", "AXComboBox"]
        for up in [26, 56, 90, 124, 160, 220, 300, 380] as [CGFloat] where up < frame.height - 60 {
            for across in [0.30, 0.45, 0.60, 0.75, 0.88, 0.96] as [CGFloat] {
                var found: AXUIElement?
                let x = Float(frame.minX + frame.width * across)
                let y = Float(frame.maxY - up)
                guard AXUIElementCopyElementAtPosition(app, x, y, &found) == .success, let hit = found else { continue }
                var chain: [AXUIElement] = [hit]
                while chain.count < 4, let parent = attribute(chain[chain.count - 1], kAXParentAttribute as String) { chain.append(parent as! AXUIElement) }
                let isTyping = chain.contains { typingRoles.contains(text($0, kAXRoleAttribute as String)) }
                for element in chain {
                    note(element, counts: !isTyping)
                    if let children = attribute(element, kAXChildrenAttribute as String) as? [AXUIElement] {
                        for child in children.prefix(24) { note(child, counts: !isTyping) }
                    }
                }
            }
        }
        chat.fingerprint = hasher.finalize()
    }
}
