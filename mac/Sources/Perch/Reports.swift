import Foundation

// Live reports. The Perch plug-in in each agent tells the Perch service what the agent is doing;
// this asks the service what they said. READ ONLY: it only ever asks.

/// What an agent last said about itself.
struct Report: Codable {
    var id: String
    /// Which AI it is ("Claude Code", "Codex", "Cursor"). Missing in reports kept by older builds.
    var app: String? = nil
    /// The Mac app to bring forward to reach this agent (its terminal or editor), for agents on this Mac.
    var host: String? = nil
    var isCloud: Bool
    var project: String
    /// The chat's own name, as the chat reported it.
    var title: String
    /// The task on its own list it is working on now, and the jobs its helpers are out on.
    var task: String
    var jobs: [String]
    /// "working", "needs" (it needs your OK) or "done".
    var state: String
    var line: String
    var eggs: Int
    var total: Int
    var helpers: Int
    /// Names of the last few tasks it finished, newest first ("helper:" marks a helper's job). Missing in older reports.
    var finished: [String]? = nil
    /// The chat's own one-line outcome for you, from the end of its last turn ("In short: ...").
    var summary: String? = nil
    /// When a usage limit lifts ("5pm", or a moment in ISO form), for a chat that hit one.
    var resets: String? = nil
    /// The Claude Code plug-in's version, in reports it wrote on this Mac (0.5 and later). Nil from anything else.
    var plugin: String? = nil
    var since: Date
    var at: Date
}

/// A chat as Claude lists it: every chat you have, with its real name and whether it is working, waiting on you or idle.
struct RosterChat: Codable {
    var id: String
    var title: String
    /// "working", "waiting" (on you), "idle" or "done".
    var status: String
    var updatedAt: Date
    var waitingFor: String
    var scheduled: Bool
}

final class ReportReader {
    /// Every chat you have, from the last Perch sync (empty until one has run).
    private(set) var roster: [RosterChat] = []
    private(set) var rosterAt = Date.distantPast
    private let keyFile: URL
    private let defaults = UserDefaults.standard
    /// In plain words, how the connection is doing. Shown in the control center.
    private(set) var status = "Cloud chats aren't set up."
    private(set) var isLive = false

    init() {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Perch", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        keyFile = folder.appendingPathComponent("key")
        // Copies set up before relays were your own used the first relay: keep it for them.
        if defaults.string(forKey: "server") == nil && !key.isEmpty { defaults.set("https://perch-ali-b745.vercel.app", forKey: "server") }
        // The owner once made a second, empty relay by following the setup meant for others: go back to his own.
        // Only his (his Vercel team is ali-b745): anyone else's relay made from the same button is theirs to keep.
        if let s = defaults.string(forKey: "server"), s.contains("perch-relay"), s.contains("ali-b745") { defaults.set("https://perch-ali-b745.vercel.app", forKey: "server") }
        // A key box that got the key's fingerprint pasted into it: put back the key it replaced, when there is one.
        if key.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil, let before = defaults.string(forKey: "previousKey"), !before.isEmpty {
            try? before.write(to: keyFile, atomically: true, encoding: .utf8)
        }
        // The last chat list is kept on this Mac too, so a restart of Perch or of the Perch service never loses it.
        if let data = defaults.data(forKey: "roster"), let kept = try? JSONDecoder().decode([RosterChat].self, from: data) {
            roster = kept
            rosterAt = Date(timeIntervalSince1970: defaults.double(forKey: "rosterAt"))
        }
    }

    private func keepRoster(_ chats: [RosterChat], at: Date) {
        guard at > rosterAt else { return }
        roster = chats
        rosterAt = at
        if let data = try? JSONEncoder().encode(chats) { defaults.set(data, forKey: "roster") }
        defaults.set(at.timeIntervalSince1970, forKey: "rosterAt")
    }

    /// Your relay for cloud chats (see the README). Saved when you set up cloud chats.
    var server: String { defaults.string(forKey: "server") ?? "" }

    func saveServer(_ address: String) {
        var clean = address.trimmingCharacters(in: .whitespacesAndNewlines)
        while clean.hasSuffix("/") { clean.removeLast() }
        // An address typed without https:// still counts.
        if !clean.contains("://") { clean = "https://" + clean }
        guard let url = URL(string: clean), url.scheme == "https", url.host != nil else { return }
        defaults.set(clean, forKey: "server")
    }

    /// Your Perch key, kept in a file only you can read.
    var key: String {
        ((try? String(contentsOf: keyFile, encoding: .utf8)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func saveKey(_ key: String) {
        let clean = key.trimmingCharacters(in: .whitespacesAndNewlines)
        // Never save a fingerprint as the key (it's what the relay keeps, not what it accepts).
        if clean.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil {
            status = "That's the key's fingerprint, not the key. Your key wasn't changed."
            return
        }
        // Keep the one it replaces, so a wrong paste can be undone.
        if !self.key.isEmpty { defaults.set(self.key, forKey: "previousKey") }
        try? clean.write(to: keyFile, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: keyFile.path)
        status = clean.isEmpty ? "Cloud chats aren't set up." : "Checking your key."
        isLive = false
    }

    /// Asks the service for every agent's last report. Calls back on the main thread; nil means it could not ask.
    /// Whether cloud chats are set up (a key saved). Agents on this Mac need none of this.
    var cloudOn: Bool { !key.isEmpty }

    func fetch(_ done: @escaping ([Report]?) -> Void) {
        let key = self.key
        if key.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil {
            status = "The key box has the key's fingerprint, not the key itself. Paste your Flockmind key there."
            isLive = false
            done(nil)
            return
        }
        guard !key.isEmpty, !server.isEmpty, let url = URL(string: server + "/api/flock") else {
            status = key.isEmpty ? "Cloud chats aren't set up." : "Add your relay's address."
            isLive = false
            done(nil)
            return
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        URLSession.shared.dataTask(with: request) { [weak self] data, response, _ in
            var reports: [Report]? = nil
            var status = "Can't reach Flockmind right now."
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            if code == 401 {
                status = "This relay doesn't accept your key. Check the address and the key in Cloud chats."
            } else if code == 200, let data = data,
                      let top = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                      let rows = top["agents"] as? [[String: Any]] {
                let number: (Any?) -> Double = { ($0 as? NSNumber)?.doubleValue ?? 0 }
                reports = rows.compactMap { row in
                    guard let id = row["id"] as? String, let state = row["state"] as? String else { return nil }
                    return Report(
                        id: id,
                        app: row["app"] as? String,
                        isCloud: (row["where"] as? String) == "cloud",
                        project: Report.shown(project: row["project"] as? String ?? ""),
                        title: row["title"] as? String ?? "",
                        task: row["task"] as? String ?? "",
                        jobs: row["jobs"] as? [String] ?? [],
                        state: state,
                        line: row["line"] as? String ?? "",
                        eggs: Int(number(row["eggs"])),
                        total: Int(number(row["total"])),
                        helpers: Int(number(row["helpers"])),
                        finished: row["finished"] as? [String], summary: row["summary"] as? String,
                        resets: row["resets"] as? String,
                        since: Date(timeIntervalSince1970: number(row["since"]) / 1000),
                        at: Date(timeIntervalSince1970: number(row["at"]) / 1000))
                }
                if let list = top["roster"] as? [String: Any], let chats = list["chats"] as? [[String: Any]], number(list["at"]) > 0 {
                    let at = Date(timeIntervalSince1970: number(list["at"]) / 1000)
                    let found = chats.compactMap { c -> RosterChat? in
                        guard let id = c["id"] as? String else { return nil }
                        return RosterChat(id: id, title: c["title"] as? String ?? "", status: c["status"] as? String ?? "idle",
                                          updatedAt: Date(timeIntervalSince1970: number(c["updatedAt"]) / 1000),
                                          waitingFor: c["waitingFor"] as? String ?? "", scheduled: (c["scheduled"] as? Bool) ?? false)
                    }
                    DispatchQueue.main.async { self?.keepRoster(found, at: at) }
                }
                let count = reports?.count ?? 0
                status = count == 0 ? "Connected. No agent has reported yet." : (count == 1 ? "Live. 1 agent is reporting." : "Live. \(count) agents are reporting.")
                // A relay without its shared memory (an older one, or no Blob store) can miss an update now and then.
                if (top["shared"] as? Bool) != true {
                    status += " Your relay has no shared memory yet, so an update can arrive late: add a Blob store to it (see the README), or deploy it again."
                }
            }
            DispatchQueue.main.async {
                self?.status = status
                self?.isLive = reports != nil
                done(reports)
            }
        }.resume()
    }
}

extension Report {
    /// A folder still named after the app's old name ("perch", its repository before the rename) reads as Flockmind,
    /// so a bird that has only its folder for a name never says the old name. "LIfeFlow + perch" reads "LIfeFlow + Flockmind".
    static func shown(project: String) -> String {
        project.components(separatedBy: " + ").map { $0.lowercased() == "perch" ? "Flockmind" : $0 }.joined(separator: " + ")
    }
}
