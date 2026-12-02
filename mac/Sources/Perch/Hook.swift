import Foundation

// Perch's own reporter for apps that call a command on each step (their "hooks"): Codex and Cursor.
// Perch connects them for you (Connectors.swift), and they then run
//
//   /Applications/Perch.app/Contents/MacOS/Perch --report codex     (or cursor)
//
// which reads what the app says it is doing, writes one short report into Perch's folder (Local.swift) and exits.
// It keeps the same few things as the Claude Code reporter: a state, a kind of work, counts and times. It never keeps
// a message, a command, a file's name or its contents. It never changes or blocks what the agent does.

enum HookReporter {
    static func run(app: String) {
        let input = FileHandle.standardInput.readDataToEndOfFile()
        let event = (try? JSONSerialization.jsonObject(with: input)) as? [String: Any] ?? [:]
        let name = event["hook_event_name"] as? String ?? ""
        // Cursor reads an answer from every hook: "carry on". Codex wants nothing at all (plain text would reach the model).
        if app == "cursor" {
            FileHandle.standardOutput.write((name == "beforeSubmitPrompt" ? "{\"continue\":true}\n" : "{}\n").data(using: .utf8)!)
        }
        guard let raw = (event["conversation_id"] as? String) ?? (event["session_id"] as? String), !raw.isEmpty else { return }
        let id = app + "-" + String(raw.replacingOccurrences(of: "[^A-Za-z0-9_-]", with: "", options: .regularExpression).prefix(80))
        var r = LocalReports.read(id: id)
        let now = Date().timeIntervalSince1970 * 1000
        let today = DateFormatter.localizedString(from: Date(), dateStyle: .short, timeStyle: .none)
        if r["day"] as? String != today { r["eggs"] = 0; r["day"] = today }
        r["id"] = id
        r["app"] = app == "codex" ? "Codex" : "Cursor"
        r["host"] = host(app)
        let folder = (event["cwd"] as? String) ?? ((event["workspace_roots"] as? [String])?.first ?? "")
        if !folder.isEmpty { r["project"] = String((folder as NSString).lastPathComponent.prefix(60)) }
        if r["title"] == nil, let project = r["project"] as? String { r["title"] = project }
        let eggs = r["eggs"] as? Int ?? 0
        let helpers = r["helpers"] as? Int ?? 0

        switch name {
        case "UserPromptSubmit", "beforeSubmitPrompt":
            r["state"] = "working"; r["line"] = "On it"; r["since"] = now
        case "PreToolUse", "PostToolUse", "postToolUse":
            if r["state"] as? String != "working" { r["since"] = now }
            r["state"] = "working"
            r["line"] = step(event["tool_name"] as? String ?? "")
        case "afterShellExecution":
            r["state"] = "working"; r["line"] = "Running a command"
        case "afterFileEdit":
            r["state"] = "working"; r["line"] = "Writing code"
        case "afterMCPExecution":
            r["state"] = "working"; r["line"] = "Using a connector"
        case "PermissionRequest":
            r["state"] = "needs"; r["line"] = "Needs your OK"
        case "SubagentStart", "subagentStart":
            r["helpers"] = helpers + 1; r["line"] = "Sent a helper"
        case "SubagentStop", "subagentStop":
            r["helpers"] = max(0, helpers - 1); r["eggs"] = eggs + 1; r["line"] = "A helper finished"
        case "Stop", "stop":
            // A finished turn is a finished task: an egg. An interrupted or failed one isn't.
            let status = event["status"] as? String ?? "completed"
            if status == "completed" { r["eggs"] = eggs + 1 }
            r["state"] = "done"; r["line"] = ""; r["helpers"] = 0
        case "Interrupt":
            r["state"] = "done"; r["line"] = ""; r["helpers"] = 0
        default:
            return
        }
        if r["state"] == nil { r["state"] = "working" }
        if r["since"] == nil { r["since"] = now }
        r["at"] = now
        LocalReports.write(r, id: id)
    }

    /// One step, said the way a person would. Never the command or the file.
    static func step(_ tool: String) -> String {
        switch tool {
        case "Bash", "Shell", "shell", "exec_command": return "Running a command"
        case "apply_patch", "Write", "Edit", "Delete": return "Writing code"
        case "Read", "read_file", "view_image": return "Reading the code"
        case "Grep", "Glob", "grep", "list_dir": return "Searching the code"
        case "spawn_agent", "Agent", "Task": return "Sent a helper"
        case "web_search", "WebSearch": return "Researching online"
        case "update_plan", "TodoWrite": return "Planning the next steps"
        default:
            if tool.hasPrefix("MCP:") || tool.hasPrefix("mcp__") { return "Using a connector" }
            return "Working"
        }
    }

    /// The Mac app this agent runs in, so Perch can bring it forward.
    static func host(_ app: String) -> String {
        if app == "cursor" { return "Cursor" }
        let names = ["Apple_Terminal": "Terminal", "iTerm.app": "iTerm2", "WarpTerminal": "Warp", "ghostty": "Ghostty", "WezTerm": "WezTerm", "vscode": "Code", "zed": "Zed"]
        let env = ProcessInfo.processInfo.environment
        if env["CURSOR_TRACE_ID"] != nil { return "Cursor" }
        return names[env["TERM_PROGRAM"] ?? ""] ?? "Codex"
    }
}
