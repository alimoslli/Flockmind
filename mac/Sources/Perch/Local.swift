import Foundation

// Agents on this Mac that tell Perch what they are doing through their own hooks (Codex, Cursor, Claude Code without
// a cloud relay) leave their last report in a folder only you can read:
//
//   ~/Library/Application Support/Perch/agents/<agent id>.json
//
// Nothing goes over the network for them. Perch reads the folder every two seconds, and a report not touched for a
// week is deleted.

enum LocalReports {
    static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Perch", isDirectory: true).appendingPathComponent("agents", isDirectory: true)
    }

    static let keep: TimeInterval = 7 * 86_400

    /// Every report in the folder, as Perch's own reports.
    static func read() -> [Report] {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey]) else { return [] }
        let cutoff = Date().addingTimeInterval(-keep)
        var found: [Report] = []
        for file in files where file.pathExtension == "json" {
            let changed = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            if changed < cutoff { try? fm.removeItem(at: file); continue }
            guard let data = try? Data(contentsOf: file),
                  let row = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let report = report(from: row) else { continue }
            found.append(report)
        }
        return found
    }

    /// A report as written by a hook (the same fields the Perch service keeps).
    static func report(from row: [String: Any]) -> Report? {
        guard let id = row["id"] as? String, id.range(of: "^[A-Za-z0-9_:.-]{4,120}$", options: .regularExpression) != nil,
              let state = row["state"] as? String, ["working", "needs", "done", "limit"].contains(state) else { return nil }
        let number: (Any?) -> Double = { ($0 as? NSNumber)?.doubleValue ?? 0 }
        let text: (String, Int) -> String = { key, max in String((row[key] as? String ?? "").prefix(max)) }
        return Report(
            id: id, app: text("app", 40), host: text("host", 40), isCloud: false, project: Report.shown(project: text("project", 60)), title: text("title", 60),
            task: text("task", 80), jobs: (row["jobs"] as? [String] ?? []).prefix(3).map { String($0.prefix(60)) },
            state: state, line: text("line", 100), eggs: Int(number(row["eggs"])), total: Int(number(row["total"])),
            helpers: Int(number(row["helpers"])), finished: row["finished"] as? [String], summary: row["summary"] as? String,
            resets: state == "limit" ? text("resets", 40) : nil,
            plugin: (row["plugin"] as? String).map { String($0.prefix(20)) },
            since: Date(timeIntervalSince1970: number(row["since"]) / 1000), at: Date(timeIntervalSince1970: number(row["at"]) / 1000))
    }

    /// Writes an agent's report in one step, so Perch never reads half a file.
    static func write(_ row: [String: Any], id: String) {
        let fm = FileManager.default
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard let data = try? JSONSerialization.data(withJSONObject: row) else { return }
        let safe = id.replacingOccurrences(of: "[^A-Za-z0-9_.-]", with: "_", options: .regularExpression)
        let file = folder.appendingPathComponent(safe + ".json")
        try? data.write(to: file, options: .atomic)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    static func read(id: String) -> [String: Any] {
        let safe = id.replacingOccurrences(of: "[^A-Za-z0-9_.-]", with: "_", options: .regularExpression)
        guard let data = try? Data(contentsOf: folder.appendingPathComponent(safe + ".json")),
              let row = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return [:] }
        return row
    }
}
