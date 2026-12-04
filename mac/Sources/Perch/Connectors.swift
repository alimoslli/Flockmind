import AppKit
import CryptoKit
import Security

// "Your AI": the apps Perch can hear from, and the one-tap way to connect each.
//
//   Claude Code  chats on this Mac show up by themselves (Perch reads Claude Code's own files); the Perch plug-in adds
//                tasks, helpers and "needs you". Cloud chats need a relay (README).
//   Codex        Perch adds itself to ~/.codex/hooks.json. Codex asks you to approve a new hook once (type /hooks).
//   Cursor       Perch adds itself to ~/.cursor/hooks.json. Only "after" hooks, so it can never block or approve a step.
//
// Connecting only ever adds Perch's own lines; anything else in those files is kept, and a copy of the file as it
// was is saved next to it the first time.

enum Connectors {
    private static let home = FileManager.default.homeDirectoryForCurrentUser

    /// The command an app runs on each step.
    static func command(_ app: String) -> String {
        "\"\(Rename.program)\" --report \(app)"
    }

    private static func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: home.appendingPathComponent(path).path) }
    private static func text(_ path: String) -> String { (try? String(contentsOf: home.appendingPathComponent(path), encoding: .utf8)) ?? "" }

    static var claudePlugin: Bool { text(".claude/settings.json").contains("perch@perch") }
    static var codexOn: Bool { text(".codex/hooks.json").contains("--report codex") }
    static var cursorOn: Bool { text(".cursor/hooks.json").contains("--report cursor") }
    static var geminiOn: Bool { text(".gemini/settings.json").contains("--report gemini") }

    /// What the Perch window shows under Your AI. `pluginBehind`: the Claude Code plug-in is older than this build expects.
    static func status(pluginBehind: Bool = false) -> [[String: Any]] {
        var out: [[String: Any]] = []
        if exists(".claude") {
            if !claudePlugin {
                out.append(["key": "claude", "name": "Claude Code", "status": "ready", "note": "Chats on this Mac already show up. Add the plug-in for tasks and \"needs you\".", "action": "Add the plug-in"])
            } else if pluginBehind {
                out.append(["key": "claudeUpdate", "name": "Claude Code", "status": "update", "note": "Your plug-in has an update. Copy one line into Terminal to get it.", "action": "Copy the line"])
            } else {
                out.append(["key": "claude", "name": "Claude Code", "status": "connected", "note": "Chats on this Mac report tasks, helpers and when they need you."])
            }
        } else {
            out.append(["key": "claude", "name": "Claude Code", "status": "missing", "note": "Not on this Mac. For chats on claude.ai, see Cloud chats."])
        }
        if exists(".claude") {
            out.append(UsageMeter.isOn
                ? ["key": "usage", "name": "Usage limit", "status": "connected", "note": "Your birds warn you at 80% and 95%, and play dead when you hit the limit."]
                : ["key": "usage", "name": "Usage limit", "status": "off", "note": "Warns you before you hit your Claude limit. Your own status line keeps showing as it does.", "action": "Turn on"])
        }
        if exists(".codex") {
            out.append(codexOn
                ? ["key": "codex", "name": "Codex", "status": "connected", "note": "Codex asks you to trust a new hook once. Until you do, Codex stays quiet here."]
                : ["key": "codex", "name": "Codex", "status": "off", "note": "The app, the terminal and the editor extension.", "action": "Connect"])
        } else {
            out.append(["key": "codex", "name": "Codex", "status": "missing", "note": "Open Codex once, then come back."])
        }
        if exists(".gemini") {
            out.append(geminiOn
                ? ["key": "gemini", "name": "Gemini CLI", "status": "connected", "note": "Each step, its to-do list and when it needs your OK."]
                : ["key": "gemini", "name": "Gemini CLI", "status": "off", "note": "Google's Gemini in your terminal.", "action": "Connect"])
        }
        if exists(".cursor") {
            out.append(cursorOn
                ? ["key": "cursor", "name": "Cursor", "status": "connected", "note": "Its agent reports each step and when it's done."]
                : ["key": "cursor", "name": "Cursor", "status": "off", "note": "Cursor's agent, in the editor.", "action": "Connect"])
        } else {
            out.append(["key": "cursor", "name": "Cursor", "status": "missing", "note": "Open Cursor once, then come back."])
        }
        return out
    }

    /// Connects one app. Returns a short sentence to show, or nil when it worked without one.
    static func connect(_ key: String) -> String? {
        switch key {
        case "claude":
            // The repository's name today. GitHub forwards it once it is renamed Flockmind, so this keeps working.
            let line = "claude plugin marketplace add alimoslli/Perch && claude plugin install perch@perch"
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(line, forType: .string)
            return "Copied. Paste it into Terminal and press Return, then restart Claude Code. In the Claude app you can also add it under Customize → Plugins. To get its updates by itself, in Claude Code type /plugin, open Marketplaces, choose perch and turn on auto-update."
        case "claudeUpdate":
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(PluginCheck.updateLine, forType: .string)
            return "Copied. Paste it into Terminal and press Return, then restart Claude Code. To get updates by itself from now on, in Claude Code type /plugin, open Marketplaces, choose perch and turn on auto-update."
        case "codex":
            let events = ["UserPromptSubmit", "PreToolUse", "PermissionRequest", "SubagentStart", "SubagentStop", "Stop", "Interrupt"]
            let ok = edit(".codex/hooks.json") { root in
                var hooks = root["hooks"] as? [String: Any] ?? [:]
                for event in events {
                    var groups = withoutPerch(hooks[event] as? [[String: Any]] ?? [])
                    // Codex lets the Interrupt hook run for 3 seconds at most.
                    groups.append(["hooks": [["type": "command", "command": command("codex"), "timeout": event == "Interrupt" ? 3 : 5, "async": true]]])
                    hooks[event] = groups
                }
                root["hooks"] = hooks
            }
            return ok ? "Connected. Codex wants you to trust a new hook once. If the Codex app doesn't ask you, open Terminal, run: npx @openai/codex  then type /hooks and trust the lines that run Flockmind.app. The app and Terminal share that choice." : "Flockmind couldn't change ~/.codex/hooks.json. Is it valid JSON?"
        case "cursor":
            // Only hooks that can't change what the agent does. Never the "before" ones, which can block or approve.
            let events = ["beforeSubmitPrompt", "postToolUse", "afterShellExecution", "afterFileEdit", "afterMCPExecution", "subagentStop", "stop"]
            let ok = edit(".cursor/hooks.json") { root in
                if root["version"] == nil { root["version"] = 1 }
                var hooks = root["hooks"] as? [String: Any] ?? [:]
                for event in events {
                    var list = withoutPerch(hooks[event] as? [[String: Any]] ?? [])
                    list.append(["command": command("cursor"), "timeout": 5])
                    hooks[event] = list
                }
                root["hooks"] = hooks
            }
            return ok ? "Connected. Start a new chat in Cursor and its bird appears." : "Flockmind couldn't change ~/.cursor/hooks.json. Is it valid JSON?"
        case "gemini":
            // Gemini waits for each hook, so Flockmind answers at once; it never blocks or approves anything.
            let tools = ["BeforeTool", "AfterTool"], events = ["BeforeAgent", "BeforeTool", "AfterTool", "AfterAgent", "Notification", "SessionEnd"]
            let ok = edit(".gemini/settings.json") { root in
                var hooks = root["hooks"] as? [String: Any] ?? [:]
                for event in events {
                    var groups = withoutPerch(hooks[event] as? [[String: Any]] ?? [])
                    var group: [String: Any] = ["hooks": [["type": "command", "name": "flockagents", "command": command("gemini"), "timeout": 5000]]]
                    if tools.contains(event) { group["matcher"] = "*" }
                    groups.append(group)
                    hooks[event] = groups
                }
                root["hooks"] = hooks
            }
            return ok ? "Connected. Start a new Gemini session and its bird appears." : "Flockmind couldn't change ~/.gemini/settings.json. Is it valid JSON?"
        case "usage":
            return UsageMeter.turnOn() ? "On. It starts with your next Claude Code reply." : "Flockmind couldn't change ~/.claude/settings.json. Is it valid JSON?"
        default:
            return nil
        }
    }

    /// Takes out Perch's own earlier lines (so connecting twice never doubles them), keeps everyone else's.
    private static func withoutPerch(_ list: [[String: Any]]) -> [[String: Any]] {
        list.compactMap { entry in
            if let cmd = entry["command"] as? String { return cmd.contains("Perch") && cmd.contains("--report") ? nil : entry }
            guard var inner = entry["hooks"] as? [[String: Any]] else { return entry }
            inner.removeAll { (($0["command"] as? String) ?? "").contains("--report") && (($0["command"] as? String) ?? "").contains("Perch") }
            if inner.isEmpty { return nil }
            var kept = entry
            kept["hooks"] = inner
            return kept
        }
    }

    /// Reads a JSON file (or starts an empty one), lets `change` add to it, and writes it back. Keeps a copy of the
    /// original the first time. Refuses to touch a file it can't read as JSON.
    private static func edit(_ path: String, _ change: (inout [String: Any]) -> Void) -> Bool {
        let url = home.appendingPathComponent(path)
        let fm = FileManager.default
        var root: [String: Any] = [:]
        if let data = try? Data(contentsOf: url), !data.isEmpty {
            guard let parsed = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return false }
            root = parsed
            let backup = url.appendingPathExtension("before-perch")
            if !fm.fileExists(atPath: backup.path) { try? data.write(to: backup) }
        }
        change(&root)
        guard let out = try? JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else { return false }
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        return (try? out.write(to: url, options: .atomic)) != nil
    }

    // ---- Cloud chats: your own relay ----

    /// A new random key for cloud chats: "perch_" and 48 letters and numbers.
    static func newKey() -> String {
        let chars = Array("abcdefghijklmnopqrstuvwxyz0123456789")
        var bytes = [UInt8](repeating: 0, count: 48)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return "perch_" + String(bytes.map { chars[Int($0) % chars.count] })
    }

    /// The key's fingerprint, which is all the relay ever keeps.
    static func fingerprint(_ key: String) -> String {
        SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// Vercel's one-click page for your own copy of the relay.
    static let deployURL = URL(string: "https://vercel.com/new/clone?repository-url=https%3A%2F%2Fgithub.com%2Falimoslli%2FPerch&root-directory=server&project-name=flockmind-relay&repository-name=flockmind-relay&env=PERCH_KEY_SHA256&envDescription=Paste%20the%20fingerprint%20Flockmind%20copied%20for%20you")!
}
