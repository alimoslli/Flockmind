import AppKit
import ApplicationServices

// Which chat is open. READ ONLY, and nothing leaves this Mac.
// With the Mac's Accessibility permission, Perch can see which app is in front, the name of its window,
// where that window is, and the short pieces of text it shows (such as "Thinking"). Perch only reads the
// windows of AI apps; for any other app it looks at nothing but the app's name.

struct FrontChat {
    var app: String
    var bundleId: String
    var isAIApp: Bool
    /// The window's name: in most chat apps, the name of the open chat.
    var title: String
    /// The window on screen, measured from the top left of the main display.
    var frame: CGRect?
    /// Short pieces of text seen in the window, in reading order. Empty for apps that are not AI apps.
    var texts: [String]
    /// Whether the window looks like the agent is working right now.
    var looksBusy: Bool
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

    /// What is in front right now, or nil when Perch isn't allowed to look or Perch itself is in front.
    func read() -> FrontChat? {
        guard isAllowed, let app = NSWorkspace.shared.frontmostApplication else { return nil }
        if app.processIdentifier == ProcessInfo.processInfo.processIdentifier { return nil }
        let name = app.localizedName ?? "An app"
        let bundleId = app.bundleIdentifier ?? ""
        let ai = isAI(name: name, bundleId: bundleId)
        var chat = FrontChat(app: name, bundleId: bundleId, isAIApp: ai, title: "", frame: nil, texts: [], looksBusy: false)
        guard ai else { return chat }

        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.4)
        // Apps built like web pages keep their text hidden from the Mac until asked once.
        if !opened.contains(app.processIdentifier) {
            opened.insert(app.processIdentifier)
            AXUIElementSetAttributeValue(element, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        }
        guard let windowValue = attribute(element, kAXFocusedWindowAttribute as String) else { return chat }
        let window = windowValue as! AXUIElement
        chat.title = (attribute(window, kAXTitleAttribute as String) as? String) ?? ""

        var origin = CGPoint.zero
        var size = CGSize.zero
        if let value = attribute(window, kAXPositionAttribute as String) { AXValueGetValue(value as! AXValue, .cgPoint, &origin) }
        if let value = attribute(window, kAXSizeAttribute as String) { AXValueGetValue(value as! AXValue, .cgSize, &size) }
        if size.width > 50 && size.height > 50 { chat.frame = CGRect(origin: origin, size: size) }

        chat.texts = collectTexts(window, budget: 1.2)
        let busyWords = ["thinking", "working", "pondering", "running", "generating", "searching", "reading", "writing"]
        chat.looksBusy = chat.texts.contains { text in
            let low = text.lowercased()
            if low.hasPrefix("[button]") { return low.contains("stop") || low.contains("interrupt") }
            return busyWords.contains { low.hasPrefix($0) } && low.count < 40
        }
        return chat
    }

    /// Short texts and button names in the window, walking it top to bottom, within a time limit.
    private func collectTexts(_ root: AXUIElement, budget: TimeInterval) -> [String] {
        var found: [String] = []
        var stack: [AXUIElement] = [root]
        var visited = 0
        let started = Date()
        while let element = stack.popLast(), visited < 5000, Date().timeIntervalSince(started) < budget {
            visited += 1
            let role = (attribute(element, kAXRoleAttribute as String) as? String) ?? ""
            if role == (kAXStaticTextRole as String) {
                if let text = attribute(element, kAXValueAttribute as String) as? String { keep(text, in: &found) }
            } else if role == (kAXButtonRole as String) {
                let label = (attribute(element, kAXTitleAttribute as String) as? String) ?? (attribute(element, kAXDescriptionAttribute as String) as? String) ?? ""
                if !label.isEmpty { keep("[button] " + label, in: &found) }
            }
            if let children = attribute(element, kAXChildrenAttribute as String) as? [AXUIElement] {
                stack.append(contentsOf: children.reversed())
            }
        }
        return Array(found.suffix(60))
    }

    private func keep(_ raw: String, in found: inout [String]) {
        let text = raw.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        guard text.count >= 2 && text.count <= 90 else { return }
        found.append(text)
    }
}
