import AppKit
import ApplicationServices

// Which chat is open. READ ONLY, and nothing leaves this Mac.
// With the Mac's Accessibility permission, Perch can see which app is in front and, for AI apps only,
// the name of the open chat and whether it is working. For any other app it looks at nothing but the name.
//
// Two kinds of look. A slow one, every several seconds: the chat's name and the other chats in the side list.
// A quick one, about once a second: the bottom of the window, to tell whether the agent is working.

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
    /// How many letters are in the box you type in.
    var typed = 0
    /// Whether the box you type in just emptied: you hit send.
    var justSent = false
    /// How long this look took, in thousandths of a second.
    var tookMs = 0
    /// Whether this app is the one in front.
    var isFront = false
    /// The other chats named in the app's side list: their name and their own key.
    var listed: [(title: String, key: String)] = []
}

final class FrontWatcher {
    private var opened = Set<pid_t>()
    private var lastFingerprint: [String: Int] = [:]
    private var changes: [String: [Date]] = [:]
    private var lastTyped: [String: Int] = [:]
    private var typedChangedAt: [String: Date] = [:]
    private var sentAt: [String: Date] = [:]
    /// The last slow look at each app, reused by the quick looks in between.
    private var slow: [pid_t: (chat: FrontChat, at: Date, windowTitle: String)] = [:]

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
        let started = Date()
        let name = app.localizedName ?? "An app"
        let bundleId = app.bundleIdentifier ?? ""
        var chat = FrontChat(app: name, bundleId: bundleId, isAIApp: true, title: "", key: "", looksBusy: false)

        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.25)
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

        // The slow look: at most every eight seconds, or at once when the window's name changes.
        let pid = app.processIdentifier
        if let known = slow[pid], Date().timeIntervalSince(known.at) < 8, known.windowTitle == chat.windowTitle {
            chat.title = known.chat.title
            chat.key = known.chat.key
            chat.pageTitle = known.chat.pageTitle
            chat.pagePath = known.chat.pagePath
            chat.links = known.chat.links
            chat.listed = known.chat.listed
        } else {
            walk(window, into: &chat, budget: 0.7)
            identify(&chat, appName: name)
            slow[pid] = (chat: chat, at: Date(), windowTitle: chat.windowTitle)
        }

        // The quick look, every time.
        var origin = CGPoint.zero
        var size = CGSize.zero
        if let value = attribute(window, kAXPositionAttribute as String) { AXValueGetValue(value as! AXValue, .cgPoint, &origin) }
        if let value = attribute(window, kAXSizeAttribute as String) { AXValueGetValue(value as! AXValue, .cgSize, &size) }
        let frame = CGRect(origin: origin, size: size)
        if frame.width > 200 && frame.height > 200 { probeBottom(element, frame: frame, into: &chat, budget: 0.35) }
        judge(&chat)
        chat.tookMs = Int(Date().timeIntervalSince(started) * 1000)
        return chat
    }

    /// Works out the chat's name and key from what the slow look found.
    private func identify(_ chat: inout FrontChat, appName: String) {
        // The chat's name: the side list's entry for this page, else the page's own name, else the window's.
        let appWords = Set([appName.lowercased(), "claude", "chatgpt", "codex", "cursor", "new chat", "new session", ""])
        var title = ""
        if !chat.pagePath.isEmpty, let match = chat.links.first(where: { $0.path == chat.pagePath && !$0.title.isEmpty }) { title = match.title }
        if title.isEmpty { title = cleaned(chat.pageTitle) }
        if appWords.contains(title.lowercased()) { title = cleaned(chat.windowTitle) }
        if appWords.contains(title.lowercased()) { title = "" }
        chat.title = title
        let ownPath = chat.pagePath.split(separator: "/").count >= 2 ? chat.pagePath : ""
        chat.key = title.isEmpty && ownPath.isEmpty ? "" : "front:\(appName):\(ownPath.isEmpty ? title : ownPath)"

        // The side list: links to other chats of the same kind as this page (their address ends in a long id).
        let kind = chat.pagePath.split(separator: "/").first.map(String.init) ?? ""
        var known = Set<String>()
        for link in chat.links {
            let parts = link.path.split(separator: "/")
            guard parts.count >= 2, let last = parts.last, last.count >= 16, last.contains(where: { $0.isNumber }) else { continue }
            if !kind.isEmpty && String(parts[0]) != kind { continue }
            let key = "front:\(appName):\(link.path)"
            if key != chat.key && known.insert(key).inserted { chat.listed.append((title: link.title, key: key)) }
        }
    }

    /// Decides whether the chat is working, from four signs.
    private func judge(_ chat: inout FrontChat) {
        guard !chat.key.isEmpty else { return }
        let now = Date()
        // 1. A line that says so.
        let busyWords = ["thinking", "working", "pondering", "running", "generating", "searching", "reading", "writing", "analyzing"]
        let saysBusy = chat.bottom.contains { line in
            let low = line.lowercased()
            if low.hasPrefix("[button]") { return false }
            return low.contains("to interrupt") || (low.count < 40 && busyWords.contains { low.hasPrefix($0) })
        }
        // 2. The words at the end of the chat keep changing, as they do while an answer is written or a timer counts.
        let moved = lastFingerprint[chat.key].map { $0 != chat.fingerprint } ?? false
        if moved { changes[chat.key, default: []].append(now) }
        lastFingerprint[chat.key] = chat.fingerprint
        let recent = (changes[chat.key] ?? []).filter { now.timeIntervalSince($0) < 7 }
        changes[chat.key] = recent
        if let last = recent.last { chat.isChanging = recent.count >= 2 && now.timeIntervalSince(last) < 4 }
        // 3. You hit send: the box you type in changed sharply and, at the same moment, the chat got something new.
        //    Typing alone changes the box but not the chat, so it never counts. This is working for a few seconds,
        //    until the other signs take over.
        let typedBefore = lastTyped[chat.key] ?? chat.typed
        if abs(chat.typed - typedBefore) >= 3 { typedChangedAt[chat.key] = now }
        lastTyped[chat.key] = chat.typed
        if moved, let typedAt = typedChangedAt[chat.key], now.timeIntervalSince(typedAt) < 2.5 {
            sentAt[chat.key] = now
            typedChangedAt[chat.key] = nil
            chat.justSent = true
        }
        let sentLately = sentAt[chat.key].map { now.timeIntervalSince($0) < 8 } ?? false
        // 4. A stop button (found by the quick look).
        chat.looksBusy = chat.hasStop || saysBusy || chat.isChanging || sentLately
    }

    /// "My chat - Claude" becomes "My chat".
    private func cleaned(_ title: String) -> String {
        var out = title
        // The longer endings first, so "My chat - Claude Code" loses all of it.
        for tail in [" - Claude Code", " | Claude Code", " – Claude Code", " — Claude Code", " - Claude", " | Claude", " – Claude", " — Claude", " - ChatGPT", " | ChatGPT", " – ChatGPT"] where out.hasSuffix(tail) {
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

    /// The quick look: a few spots along the bottom of the window, where chat apps keep the box you type in and
    /// the end of the conversation. It stops when its time is up, so it can run about once a second.
    private func probeBottom(_ app: AXUIElement, frame: CGRect, into chat: inout FrontChat, budget: TimeInterval) {
        let started = Date()
        var seen = Set<String>()
        var hasher = Hasher()
        let typingRoles: Set<String> = ["AXTextArea", "AXTextField", "AXComboBox"]
        var typedSeen = Set<String>()

        func note(_ element: AXUIElement, role: String, isTyping: Bool) {
            if role == (kAXButtonRole as String) {
                let name = label(element)
                guard !name.isEmpty, name.count <= 60 else { return }
                let low = name.lowercased()
                if low.contains("stop") || low.contains("interrupt") || low.contains("cancel response") { chat.hasStop = true }
                if seen.insert("[button] " + name).inserted && chat.bottom.count < 40 { chat.bottom.append("[button] " + name) }
            } else if role == (kAXStaticTextRole as String) || typingRoles.contains(role) {
                let value = text(element, kAXValueAttribute as String)
                guard value.count >= 1 else { return }
                if isTyping || typingRoles.contains(role) {
                    // What you are typing yourself must not look like the agent writing.
                    if typedSeen.insert(value).inserted { chat.typed += value.count }
                    return
                }
                guard value.count >= 2 else { return }
                hasher.combine(String(value.prefix(400)))
                if value.count <= 80 && seen.insert(value).inserted && chat.bottom.count < 40 { chat.bottom.append(value) }
            }
        }

        spots: for up in [34, 78, 130, 200, 290] as [CGFloat] where up < frame.height - 60 {
            for across in [0.38, 0.58, 0.78, 0.94] as [CGFloat] {
                if Date().timeIntervalSince(started) > budget { break spots }
                var found: AXUIElement?
                let x = Float(frame.minX + frame.width * across)
                let y = Float(frame.maxY - up)
                guard AXUIElementCopyElementAtPosition(app, x, y, &found) == .success, let hit = found else { continue }
                var chain: [(AXUIElement, String)] = [(hit, text(hit, kAXRoleAttribute as String))]
                while chain.count < 3, let parent = attribute(chain[chain.count - 1].0, kAXParentAttribute as String) {
                    let element = parent as! AXUIElement
                    chain.append((element, text(element, kAXRoleAttribute as String)))
                }
                let isTyping = chain.contains { typingRoles.contains($0.1) }
                for (index, link) in chain.enumerated() {
                    note(link.0, role: link.1, isTyping: isTyping)
                    // Only the spot itself and its parent show their children: enough to see a button beside it.
                    guard index < 2, let children = attribute(link.0, kAXChildrenAttribute as String) as? [AXUIElement] else { continue }
                    for child in children.prefix(8) { note(child, role: text(child, kAXRoleAttribute as String), isTyping: isTyping) }
                }
            }
        }
        chat.fingerprint = hasher.finalize()
    }
}
