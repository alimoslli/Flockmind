import Foundation

// Perch's own reporter for apps that call a command on each step (their "hooks"): Codex, Cursor and Gemini CLI.
// Perch connects them for you (Connectors.swift), and they then run
//
//   /Applications/FlockAgents.app/Contents/MacOS/Perch --report codex     (or cursor, or gemini)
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
        // Gemini CLI reads JSON from every hook and waits for it: an empty answer, at once, changes nothing.
        if app == "gemini" { FileHandle.standardOutput.write("{}\n".data(using: .utf8)!) }
        guard let raw = (event["conversation_id"] as? String) ?? (event["session_id"] as? String), !raw.isEmpty else { return }
        let id = app + "-" + String(raw.replacingOccurrences(of: "[^A-Za-z0-9_-]", with: "", options: .regularExpression).prefix(80))
        var r = LocalReports.read(id: id)
        let now = Date().timeIntervalSince1970 * 1000
        let today = DateFormatter.localizedString(from: Date(), dateStyle: .short, timeStyle: .none)
        // A new day: eggs and their names start over.
        if r["day"] as? String != today { r["eggs"] = 0; r["finished"] = []; r["done"] = []; r["day"] = today }
        r["id"] = id
        r["app"] = app == "codex" ? "Codex" : app == "gemini" ? "Gemini" : "Cursor"
        r["host"] = host(app)
        let folder = (event["cwd"] as? String) ?? ((event["workspace_roots"] as? [String])?.first ?? "")
        if !folder.isEmpty { r["project"] = String((folder as NSString).lastPathComponent.prefix(60)) }
        if r["title"] == nil, let project = r["project"] as? String { r["title"] = project }
        var eggs = r["eggs"] as? Int ?? 0
        var live = r["live"] as? [String: String] ?? [:]
        var finished = r["finished"] as? [String] ?? []
        var doneKeys = r["done"] as? [String] ?? []
        var turnEggs = r["turnEggs"] as? Int ?? 0
        func lay(_ name: String) {
            eggs += 1; turnEggs += 1
            finished = Array(([String(name.prefix(90))] + finished).prefix(8))
        }

        switch name {
        case "UserPromptSubmit", "beforeSubmitPrompt", "BeforeAgent":
            r["state"] = "working"; r["line"] = "On it"; r["since"] = now; turnEggs = 0; r["task"] = ""
        case "PreToolUse", "PostToolUse", "postToolUse", "BeforeTool", "AfterTool":
            if r["state"] as? String != "working" { r["since"] = now }
            r["state"] = "working"
            let tool = event["tool_name"] as? String ?? ""
            r["line"] = step(tool)
            // Gemini asking you something, or its plan waiting for your OK.
            if name == "BeforeTool" && tool == "ask_user" { r["state"] = "needs"; r["line"] = "Has a question for you" }
            if name == "BeforeTool" && tool == "exit_plan_mode" { r["state"] = "needs"; r["line"] = "Wants your OK on a plan" }
            // Gemini's own to-do list: the same as Codex's plan.
            if tool == "write_todos", let input = event["tool_input"] as? [String: Any], let todos = input["todos"] as? [[String: Any]] {
                for item in todos {
                    let words = item["description"] as? String ?? ""
                    if item["status"] as? String == "in_progress" { r["task"] = String(words.prefix(80)) }
                    guard item["status"] as? String == "completed", !words.isEmpty else { continue }
                    let key = fingerprint(words)
                    if !doneKeys.contains(key) { doneKeys.append(key); lay(words) }
                }
            }
            // Codex's own plan: a finished step is an egg, by name; the step in progress is what it's on.
            if tool == "update_plan", let input = event["tool_input"] as? [String: Any], let plan = input["plan"] as? [[String: Any]] {
                for item in plan {
                    let words = item["step"] as? String ?? ""
                    if item["status"] as? String == "in_progress" { r["task"] = String(words.prefix(80)) }
                    guard item["status"] as? String == "completed", !words.isEmpty else { continue }
                    let key = fingerprint(words)
                    if !doneKeys.contains(key) { doneKeys.append(key); lay(words) }
                }
            }
        case "afterShellExecution":
            r["state"] = "working"; r["line"] = "Running a command"
        case "afterFileEdit":
            r["state"] = "working"; r["line"] = "Writing code"
        case "afterMCPExecution":
            r["state"] = "working"; r["line"] = "Using a connector"
        case "PermissionRequest":
            r["state"] = "needs"; r["line"] = "Needs your OK"
        case "Notification":
            // Gemini asking to run a tool.
            guard (event["notification_type"] as? String) == "ToolPermission" else { return }
            r["state"] = "needs"; r["line"] = "Needs your OK"
        case "SubagentStart", "subagentStart":
            // Each helper is known by its own id, so it counts once.
            let id = (event["agent_id"] as? String) ?? (event["subagent_id"] as? String) ?? UUID().uuidString
            live[id] = (event["agent_type"] as? String) ?? (event["task"] as? String) ?? "a side job"
            r["line"] = "Sent a helper"
        case "SubagentStop", "subagentStop":
            let id = (event["agent_id"] as? String) ?? (event["subagent_id"] as? String) ?? ""
            if let job = live.removeValue(forKey: id) { lay("helper:" + job) }
            else if app == "cursor" { lay("helper:" + ((event["description"] as? String) ?? (event["task"] as? String) ?? "a side job")) }
            r["line"] = "A helper finished"
        case "Stop", "stop", "AfterAgent":
            // A finished turn with no named step done is one egg for the whole thing. An interrupted or failed one isn't.
            let status = event["status"] as? String ?? "completed"
            if status == "completed" && turnEggs == 0 { lay("Finished what you asked") }
            r["state"] = "done"; r["line"] = ""; r["task"] = ""
        case "Interrupt", "SessionEnd":
            r["state"] = "done"; r["line"] = ""; r["task"] = ""
        default:
            return
        }
        r["eggs"] = eggs
        r["live"] = live
        r["helpers"] = live.count
        r["jobs"] = Array(live.values.prefix(3))
        r["finished"] = Array(finished.prefix(5))
        r["done"] = Array(doneKeys.suffix(60))
        r["turnEggs"] = turnEggs
        if r["state"] == nil { r["state"] = "working" }
        if r["since"] == nil { r["since"] = now }
        r["at"] = now
        LocalReports.write(r, id: id)
    }

    /// A short fingerprint of a step's words that stays the same every run (Swift's own hash changes each launch),
    /// so the same finished step is one egg.
    static func fingerprint(_ text: String) -> String {
        var h: UInt32 = 2166136261
        for byte in text.utf8 { h = (h ^ UInt32(byte)) &* 16777619 }
        return String(h, radix: 36)
    }

    /// One step, said the way a person would. Never the command or the file.
    static func step(_ tool: String) -> String {
        switch tool {
        case "Bash", "Shell", "shell", "exec_command", "run_shell_command": return "Running a command"
        case "apply_patch", "Write", "Edit", "Delete", "write_file", "replace": return "Writing code"
        case "Read", "read_file", "view_image", "read_many_files": return "Reading the code"
        case "Grep", "Glob", "grep", "list_dir", "glob", "grep_search", "search_file_content", "list_directory": return "Searching the code"
        case "spawn_agent", "Agent", "Task": return "Sent a helper"
        case "web_search", "WebSearch", "google_web_search": return "Researching online"
        case "web_fetch": return "Reading a web page"
        case "update_plan", "TodoWrite", "write_todos": return "Planning the next steps"
        case "ask_user": return "Has a question for you"
        default:
            if tool.hasPrefix("MCP:") || tool.hasPrefix("mcp__") || tool.hasPrefix("mcp_") { return "Using a connector" }
            return "Working"
        }
    }

    /// The Mac app this agent runs in, so Perch can bring it forward.
    static func host(_ app: String) -> String {
        if app == "cursor" { return "Cursor" }
        let names = ["Apple_Terminal": "Terminal", "iTerm.app": "iTerm2", "WarpTerminal": "Warp", "ghostty": "Ghostty", "WezTerm": "WezTerm", "vscode": "Code", "zed": "Zed"]
        let env = ProcessInfo.processInfo.environment
        if env["CURSOR_TRACE_ID"] != nil { return "Cursor" }
        return names[env["TERM_PROGRAM"] ?? ""] ?? (app == "gemini" ? "Terminal" : "Codex")
    }
}
