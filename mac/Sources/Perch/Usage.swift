import Foundation

// How much of your Claude usage limit is used. Claude Code hands this only to its status line, so FlockAgents can
// stand in as the status line ("Perch --statusline"): it notes the numbers in its own folder, then runs the status line
// you had before, with the same input, and shows exactly what it showed. With none before, it shows a short usage line.
//
// What is kept: the percentages and reset times of the 5-hour and weekly windows, and when they were read. Nothing else
// from the status line's input.

struct UsageWindow: Codable {
    /// 0 to 100.
    var used: Double
    var resets: Date?
}

struct Usage: Codable {
    var fiveHour: UsageWindow?
    var week: UsageWindow?
    var at: Date

    /// The fuller of the windows that are still running, and its name.
    var worst: (name: String, window: UsageWindow)? {
        let now = Date()
        let live = [("5-hour", fiveHour), ("weekly", week)].compactMap { name, w -> (String, UsageWindow)? in
            guard let w = w, (w.resets ?? .distantFuture) > now else { return nil }
            return (name, w)
        }
        return live.max { $0.1.used < $1.1.used }
    }
}

enum UsageMeter {
    private static var folder: URL {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Perch", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    static var file: URL { folder.appendingPathComponent("usage.json") }
    /// The status line you had before FlockAgents stood in for it.
    static var before: URL { folder.appendingPathComponent("statusline-before.json") }

    static func read() -> Usage? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        let d = JSONDecoder(); d.dateDecodingStrategy = .secondsSince1970
        return try? d.decode(Usage.self, from: data)
    }

    /// Run by Claude Code as its status line: note the usage, then show your own status line (or a short one).
    static func runStatusLine() {
        let input = FileHandle.standardInput.readDataToEndOfFile()
        var usage: Usage?
        if let root = (try? JSONSerialization.jsonObject(with: input)) as? [String: Any], let limits = root["rate_limits"] as? [String: Any] {
            func window(_ key: String) -> UsageWindow? {
                guard let w = limits[key] as? [String: Any], let used = (w["used_percentage"] as? NSNumber)?.doubleValue else { return nil }
                let resets = (w["resets_at"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
                return UsageWindow(used: max(0, min(100, used)), resets: resets)
            }
            usage = Usage(fiveHour: window("five_hour"), week: window("seven_day"), at: Date())
            if usage?.fiveHour != nil || usage?.week != nil {
                let e = JSONEncoder(); e.dateEncodingStrategy = .secondsSince1970
                if let data = try? e.encode(usage) { try? data.write(to: file, options: .atomic) }
            }
        }
        if let old = previous(), let cmd = old["command"] as? String, !cmd.isEmpty {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/sh")
            p.arguments = ["-c", cmd]
            let inPipe = Pipe(), outPipe = Pipe()
            p.standardInput = inPipe; p.standardOutput = outPipe; p.standardError = FileHandle.nullDevice
            if (try? p.run()) != nil {
                inPipe.fileHandleForWriting.write(input)
                try? inPipe.fileHandleForWriting.close()
                let out = outPipe.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                FileHandle.standardOutput.write(out)
            }
            return
        }
        // No status line of your own: a short, quiet one.
        if let w = usage?.worst {
            print("\(w.name) limit \(Int(w.window.used.rounded()))% used")
        }
    }

    static func previous() -> [String: Any]? {
        guard let data = try? Data(contentsOf: before) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    static func command() -> String {
        let path = Bundle.main.bundlePath.hasPrefix("/Applications/") ? "/Applications/Perch.app/Contents/MacOS/Perch" : (Bundle.main.executablePath ?? "Perch")
        return "\"\(path)\" --statusline"
    }

    /// Whether Claude Code's status line runs through FlockAgents now.
    static var isOn: Bool {
        let settings = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")
        guard let data = try? Data(contentsOf: settings), let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let line = root["statusLine"] as? [String: Any], let cmd = line["command"] as? String else { return false }
        return cmd.contains("--statusline") && cmd.contains("Perch")
    }

    /// Stands in for Claude Code's status line, keeping yours to run after. Returns false if settings.json can't be read.
    static func turnOn() -> Bool {
        let settings = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")
        var root: [String: Any] = [:]
        if let data = try? Data(contentsOf: settings), !data.isEmpty {
            guard let parsed = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return false }
            root = parsed
            let backup = settings.appendingPathExtension("before-perch")
            if !FileManager.default.fileExists(atPath: backup.path) { try? data.write(to: backup) }
        }
        if let line = root["statusLine"] as? [String: Any], let cmd = line["command"] as? String, !(cmd.contains("--statusline") && cmd.contains("Perch")) {
            if let keep = try? JSONSerialization.data(withJSONObject: line) { try? keep.write(to: before, options: .atomic) }
        }
        var line: [String: Any] = ["type": "command", "command": command()]
        if let old = previous(), let padding = old["padding"] { line["padding"] = padding }
        root["statusLine"] = line
        guard let out = try? JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else { return false }
        try? FileManager.default.createDirectory(at: settings.deletingLastPathComponent(), withIntermediateDirectories: true)
        return (try? out.write(to: settings, options: .atomic)) != nil
    }
}
