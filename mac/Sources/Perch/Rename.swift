import AppKit

// The app's own name on your Mac is Flockmind.app (it was Perch.app, then FlockAgents.app). Older copies update by
// installing the new build under their own name, so on its first launch there the new build renames itself, points the hooks it added
// (Codex, Cursor, Claude Code's status line) at its new place, and reopens. Its settings, its folder in Application
// Support and its permissions stay the same: they belong to the app's identity, not to its file name.

enum Rename {
    static let appName = "Flockmind.app"

    /// The command line apps run to reach Flockmind: this copy's own program, wherever it lives.
    static var program: String { Bundle.main.executablePath ?? "Perch" }

    /// Run first thing at launch. Returns true when it moved the app and a fresh copy is opening (this one should quit).
    static func moveIfNeeded() -> Bool {
        let here = Bundle.main.bundleURL
        guard here.path.hasPrefix("/Applications/"), !here.path.contains("/AppTranslocation/"), here.lastPathComponent != appName else {
            repointHooks()
            return false
        }
        let target = here.deletingLastPathComponent().appendingPathComponent(appName)
        let fm = FileManager.default
        // A Flockmind.app already there is an older leftover: put it in the Trash so this one can take its place.
        if fm.fileExists(atPath: target.path) { try? fm.trashItem(at: target, resultingItemURL: nil) }
        do { try fm.moveItem(at: here, to: target) } catch {
            repointHooks()
            return false
        }
        repointHooks(to: target.appendingPathComponent("Contents/MacOS/Perch").path)
        let reopen = Process()
        reopen.executableURL = URL(fileURLWithPath: "/bin/sh")
        reopen.arguments = ["-c", "sleep 1; open \"\(target.path)\""]
        try? reopen.run()
        return true
    }

    /// Points every line Flockmind added (Codex and Cursor hooks, Claude Code's status line) at `path`, for lines that
    /// still name an older place. Nothing else in those files changes.
    static func repointHooks(to path: String = program) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let olds = ["/Applications/Perch.app/Contents/MacOS/Perch", "/Applications/FlockAgents.app/Contents/MacOS/Perch"].filter { $0 != path }
        for file in [".codex/hooks.json", ".cursor/hooks.json", ".gemini/settings.json", ".claude/settings.json"] {
            let url = home.appendingPathComponent(file)
            guard var text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            let before = text
            for old in olds {
                text = text.replacingOccurrences(of: old, with: path)
                text = text.replacingOccurrences(of: old.replacingOccurrences(of: "/", with: "\\/"), with: path.replacingOccurrences(of: "/", with: "\\/"))
            }
            if text != before { try? text.write(to: url, atomically: true, encoding: .utf8) }
        }
    }
}
