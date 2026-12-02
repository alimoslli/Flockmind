import Foundation

// Reading your agents. READ ONLY.
// Perch looks at the session files Claude Code already keeps on this Mac
// (~/.claude/projects/<project>/<session>.jsonl). It never writes to them and never talks to an agent.
// It keeps only: the title, the kind of the last step, file names, task counts and times. Never message text.

enum AgentState {
    case working      // a step is running
    case thinking     // you sent something and no step is running
    case finished     // it answered and is waiting for you
    case resting      // nothing for a while
    case needsYou     // it is waiting for your OK (only an agent's own report can say this)
    case limited      // it hit the usage limit and is waiting for it to lift
}

struct Agent {
    let id: String
    var title: String
    var project: String
    var state: AgentState
    /// The last step, in plain words.
    var step: String
    var lastActive: Date
    /// Tasks it finished (its own checklist).
    var eggs: Int
    /// Side jobs out right now.
    var helpers: Int
    /// The task on its own list it is working on now ("" when it hasn't said).
    var task: String = ""
    /// What its helpers are out doing.
    var jobs: [String] = []
    /// Names of the last few tasks it finished, newest first ("helper:" marks a helper's job).
    var finished: [String] = []
    /// The chat's own one-line outcome for you ("In short"), or "".
    var summary: String = ""
    /// When its usage limit lifts, in plain words ("5:00 PM", "5pm"), or "".
    var resets: String = ""
    /// It asked you something and you looked: its turn is over, but nothing was finished, so it's "Your turn", never "Done".
    var answered = false
}

private let freshSeconds: TimeInterval = 120
private let tailBytes = 400_000

private let stampWithFraction: ISO8601DateFormatter = {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return f
}()
private let stampPlain = ISO8601DateFormatter()

private func stamp(_ text: String?) -> Date? {
    guard let text = text else { return nil }
    return stampWithFraction.date(from: text) ?? stampPlain.date(from: text)
}

/// One tool call, said plainly.
private func plainStep(_ tool: String, _ input: [String: Any]) -> String {
    let file: (String) -> String = { key in
        guard let path = input[key] as? String, !path.isEmpty else { return "a file" }
        return (path as NSString).lastPathComponent
    }
    switch tool {
    case "Read": return "Reading \(file("file_path"))"
    case "Edit", "MultiEdit", "Write": return "Changing \(file("file_path"))"
    case "Bash":
        if let said = input["description"] as? String, !said.isEmpty { return said }
        return "Running a command"
    case "Grep", "Glob": return "Searching the project"
    case "WebSearch", "WebFetch": return "Looking something up"
    case "Agent", "Task": return "Sent a helper"
    case "TaskCreate", "TaskUpdate", "TodoWrite": return "Updating its plan"
    default:
        if tool.hasPrefix("mcp__") {
            let parts = tool.components(separatedBy: "__")
            return "Using \(parts.count > 1 ? parts[1].replacingOccurrences(of: "_", with: " ") : "a connector")"
        }
        return "Using \(tool)"
    }
}

private func readEnd(of url: URL, bytes: Int) -> String? {
    guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
    defer { try? handle.close() }
    let size = (try? handle.seekToEnd()) ?? 0
    let start = size > UInt64(bytes) ? size - UInt64(bytes) : 0
    try? handle.seek(toOffset: start)
    let data = handle.readDataToEndOfFile()
    return String(decoding: data, as: UTF8.self)
}

private func readStart(of url: URL, bytes: Int) -> String? {
    guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
    defer { try? handle.close() }
    let data = handle.readData(ofLength: bytes)
    return String(decoding: data, as: UTF8.self)
}

private func objects(in text: String) -> [[String: Any]] {
    var out: [[String: Any]] = []
    for line in text.split(separator: "\n") {
        guard line.first == "{", let data = line.data(using: .utf8),
              let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { continue }
        out.append(o)
    }
    return out
}

final class AgentReader {
    private var titles: [String: String] = [:]
    private let fm = FileManager.default

    private var root: URL {
        if let custom = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"], !custom.isEmpty {
            return URL(fileURLWithPath: custom).appendingPathComponent("projects")
        }
        return fm.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")
    }

    /// The agents that did anything in the last two days, the most recent first.
    func read() -> [Agent] {
        guard let projects = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return [] }
        var files: [(URL, Date)] = []
        let cutoff = Date().addingTimeInterval(-2 * 86_400)
        for project in projects {
            guard let entries = try? fm.contentsOfDirectory(at: project, includingPropertiesForKeys: [.contentModificationDateKey]) else { continue }
            for file in entries where file.pathExtension == "jsonl" {
                let changed = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
                if changed > cutoff { files.append((file, changed)) }
            }
        }
        files.sort { $0.1 > $1.1 }
        return files.prefix(16).compactMap { readSession($0.0, changed: $0.1) }
    }

    private func readSession(_ url: URL, changed: Date) -> Agent? {
        guard let text = readEnd(of: url, bytes: tailBytes) else { return nil }
        let id = url.deletingPathExtension().lastPathComponent
        var title = titles[url.path]
        var project = ""
        var last = changed
        var open: [String: String] = [:]
        var step = ""
        var lastWasAnswer = false
        var done = Set<String>()
        var todoDone: Int? = nil

        for o in objects(in: text) {
            if let at = stamp(o["timestamp"] as? String), at > last { last = at }
            if (o["type"] as? String) == "ai-title", let t = o["aiTitle"] as? String, !t.isEmpty { title = t }
            if let cwd = o["cwd"] as? String, !cwd.isEmpty { project = (cwd as NSString).lastPathComponent }
            guard let message = o["message"] as? [String: Any] else { continue }
            let type = o["type"] as? String
            guard let content = message["content"] as? [[String: Any]] else {
                // A plain typed message from you: Claude is about to think.
                if type == "user", message["content"] is String { lastWasAnswer = false }
                continue
            }
            for c in content {
                let kind = c["type"] as? String
                if type == "assistant" && kind == "tool_use", let name = c["name"] as? String {
                    let input = c["input"] as? [String: Any] ?? [:]
                    if let callId = c["id"] as? String { open[callId] = name }
                    step = plainStep(name, input)
                    lastWasAnswer = false
                    if name == "TaskUpdate", (input["status"] as? String) == "completed", let task = input["taskId"] { done.insert("\(task)") }
                    if name == "TodoWrite", let todos = input["todos"] as? [[String: Any]] {
                        todoDone = todos.filter { ($0["status"] as? String) == "completed" }.count
                    }
                } else if type == "assistant" && kind == "text" {
                    lastWasAnswer = (message["stop_reason"] as? String) != "tool_use"
                } else if type == "user" && kind == "tool_result", let callId = c["tool_use_id"] as? String {
                    open[callId] = nil
                    lastWasAnswer = false
                } else if type == "user" && kind == "text" {
                    lastWasAnswer = false
                }
            }
        }

        if title == nil, let head = readStart(of: url, bytes: 200_000) {
            for o in objects(in: head) where (o["type"] as? String) == "ai-title" {
                if let t = o["aiTitle"] as? String, !t.isEmpty { title = t }
            }
        }
        if let title = title { titles[url.path] = title }

        let age = Date().timeIntervalSince(last)
        let state: AgentState
        if lastWasAnswer { state = age < 600 ? .finished : .resting }
        else if !open.isEmpty && age < 900 { state = .working }
        else if age < freshSeconds { state = .thinking }
        else { state = .resting }

        return Agent(
            id: id,
            title: title ?? (project.isEmpty ? "Untitled agent" : project),
            project: project,
            state: state,
            step: step,
            lastActive: last,
            eggs: todoDone ?? done.count,
            helpers: helpersOut(for: url))
    }

    /// Helpers keep their own files next to the session: <session>/subagents/<name>.jsonl and <name>.meta.json.
    private func helpersOut(for session: URL) -> Int {
        let dir = session.deletingPathExtension().appendingPathComponent("subagents")
        guard let entries = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey]) else { return 0 }
        var out = 0
        for file in entries where file.pathExtension == "jsonl" {
            let changed = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            guard Date().timeIntervalSince(changed) < freshSeconds else { continue }
            let metaURL = file.deletingPathExtension().appendingPathExtension("meta.json")
            if let data = try? Data(contentsOf: metaURL),
               let meta = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
               (meta["finished"] as? Bool) == true { continue }
            out += 1
        }
        return out
    }
}

/// "5 minutes ago", "yesterday".
func ago(_ date: Date) -> String {
    let minutes = Int(Date().timeIntervalSince(date) / 60)
    if minutes < 2 { return "just now" }
    if minutes < 60 { return "\(minutes) minutes ago" }
    let hours = minutes / 60
    if hours < 24 { return hours == 1 ? "1 hour ago" : "\(hours) hours ago" }
    let days = hours / 24
    return days == 1 ? "yesterday" : "\(days) days ago"
}
