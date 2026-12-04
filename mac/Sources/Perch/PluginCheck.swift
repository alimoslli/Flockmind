import Foundation

// Flockmind updates itself, but its Claude Code plug-in updates through Claude Code, and only for people who turned
// that on. So the plug-in says its version in every report it writes on this Mac (report.mjs, PLUGIN_VERSION), and
// Flockmind compares it with the version it was built with. When yours is behind, Settings shows the one line that
// updates it, and the home says so once.

enum PluginCheck {
    /// Fetches the newest plug-in listing, then updates the plug-in from it. Claude Code needs a restart afterwards.
    static let updateLine = "claude plugin marketplace update perch && claude plugin update perch@perch"

    /// The plug-in version this build was made with (plugin.json, written in by build.sh). Empty when unknown.
    static var expected: String {
        (Bundle.main.object(forInfoDictionaryKey: "PerchPluginVersion") as? String ?? "").trimmingCharacters(in: .whitespaces)
    }

    /// "0.4.3" → [0, 4, 3]. Anything that isn't plain numbers and dots → nil.
    static func parts(_ version: String) -> [Int]? {
        let pieces = version.split(separator: ".", omittingEmptySubsequences: false)
        guard !pieces.isEmpty, pieces.count <= 4 else { return nil }
        var out: [Int] = []
        for piece in pieces {
            guard !piece.isEmpty, piece.allSatisfy({ $0.isASCII && $0.isNumber }), let n = Int(piece) else { return nil }
            out.append(n)
        }
        return out
    }

    /// Whether `version` comes before `other` ("0.4.3" before "0.5.0"; "0.5" and "0.5.0" are the same).
    static func older(_ version: String, than other: String) -> Bool {
        guard let a = parts(version), let b = parts(other) else { return false }
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x < y }
        }
        return false
    }

    /// Whether the plug-in on this Mac is behind, from the reports Claude Code chats left on this Mac.
    /// - The newest report that says its version decides, if it is from the last three days.
    /// - Plug-ins before 0.5 didn't say their version: a report without one, from the last day, means an older plug-in.
    ///   A project's own copy of the reporter doesn't say one either, so a report that does always wins over it.
    /// - Never when the plug-in isn't installed, or when this build doesn't know which version to expect.
    static func behind(_ seen: [(app: String?, plugin: String?, at: Date)], expected: String, installed: Bool, now: Date = Date()) -> Bool {
        guard installed, parts(expected) != nil else { return false }
        let claude = seen.filter { $0.app == "Claude Code" && $0.at <= now.addingTimeInterval(300) }
        if let newest = claude.filter({ ($0.plugin ?? "").isEmpty == false }).max(by: { $0.at < $1.at }),
           now.timeIntervalSince(newest.at) < 3 * 86_400 {
            return older(newest.plugin ?? "", than: expected)
        }
        return claude.contains { ($0.plugin ?? "").isEmpty && now.timeIntervalSince($0.at) < 86_400 }
    }
}
