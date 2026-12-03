import AppKit

// Perch keeps itself up to date: every few hours it looks at the downloads page, and when there is a newer build it
// downloads it, checks that it is signed with Perch's own certificate, and swaps itself for it. Because every build
// carries the same signature, the Mac keeps Perch's permission across updates.

final class Updater {
    /// The public downloads page's newest build: under the app's name, and under the repository's old name (Perch) until
    /// it is renamed. Either one answering is enough, so updates work before and after the rename.
    private let pages = ["https://api.github.com/repos/alimoslli/Flockmind/releases/latest", "https://api.github.com/repos/alimoslli/Perch/releases/latest"].compactMap(URL.init(string:))
    /// The fingerprint of Perch's own signing certificate. A download signed with anything else is never installed.
    private let pinnedCertificate = "36ab8b6bc82bc6cb92040f70bf1553f44167953a"
    /// Once Perch has an Apple developer account, builds are signed with its Developer ID instead. This build only
    /// trusts that team when it was built knowing the team's id (PerchTeamID in Info.plist), so the switch is safe:
    /// one self-signed build that knows the team ships first, then the Developer ID builds.
    private var teamId: String {
        let id = (Bundle.main.object(forInfoDictionaryKey: "PerchTeamID") as? String ?? "").trimmingCharacters(in: .whitespaces)
        return id.range(of: "^[A-Z0-9]{10}$", options: .regularExpression) != nil ? id : ""
    }
    private var busy = false
    /// You pressed Check now: install as soon as it's ready, without waiting for a quiet moment.
    private var asked = false

    /// What the last check found, in plain words.
    private(set) var status = "Not checked yet."

    /// This build's number.
    var build: Int { Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0 }

    /// Updates only work from Applications: elsewhere macOS runs a hidden copy that can't be replaced.
    var canUpdate: Bool {
        let path = Bundle.main.bundlePath
        return path.hasPrefix("/Applications/") && !path.contains("/AppTranslocation/")
    }

    /// Looks for a newer build and, when there is one, installs it and reopens Perch.
    /// `ready` is asked just before the swap, so an update never lands while a card is on screen.
    func check(ready: @escaping () -> Bool = { true }, now: Bool = false, done: ((String) -> Void)? = nil) {
        if now { asked = true }
        // Already on it (downloading, or holding the update for a quiet moment): say so, and if you asked, go now.
        guard !busy else { done?(asked ? "Installing the update now." : status); return }
        guard canUpdate else { finish("Updates start once Flockmind is in Applications.", done); return }
        busy = true
        look(at: 0, ready: ready, done: done)
    }

    /// Asks one downloads page for the newest build; when it doesn't answer, the next one.
    private func look(at index: Int, ready: @escaping () -> Bool, done: ((String) -> Void)?) {
        var request = URLRequest(url: pages[index])
        request.setValue("Flockmind", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 20
        URLSession.shared.dataTask(with: request) { [weak self] data, response, _ in
            guard let self = self else { return }
            if (response as? HTTPURLResponse)?.statusCode != 200, index + 1 < self.pages.count { return self.look(at: index + 1, ready: ready, done: done) }
            guard (response as? HTTPURLResponse)?.statusCode == 200, let data = data,
                  let top = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let tag = top["tag_name"] as? String,
                  let newest = Int(tag.split(separator: ".").last ?? ""),
                  let assets = top["assets"] as? [[String: Any]],
                  let zip = assets.first(where: { ($0["name"] as? String) == "Flockmind.zip" })?["browser_download_url"] as? String,
                  let zipURL = URL(string: zip), zipURL.host == "github.com" || zipURL.host?.hasSuffix(".githubusercontent.com") == true
            else { return self.finish("Can't reach the downloads page right now.", done) }
            guard newest > self.build else { return self.finish("Flockmind is up to date (build \(self.build)).", done) }
            self.download(zipURL, newest: newest, ready: ready, done: done)
        }.resume()
    }

    private func download(_ url: URL, newest: Int, ready: @escaping () -> Bool, done: ((String) -> Void)?) {
        URLSession.shared.downloadTask(with: url) { [weak self] file, response, _ in
            guard let self = self else { return }
            guard let file = file, (response as? HTTPURLResponse)?.statusCode == 200 else {
                return self.finish("The update didn't download. Flockmind will try again later.", done)
            }
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("perch-update-\(newest)")
            try? FileManager.default.removeItem(at: folder)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let zip = folder.appendingPathComponent("Flockmind.zip")
            try? FileManager.default.moveItem(at: file, to: zip)
            guard self.run("/usr/bin/ditto", ["-x", "-k", zip.path, folder.path]).ok else {
                return self.finish("The update couldn't be opened. Flockmind will try again later.", done)
            }
            let app = folder.appendingPathComponent(Rename.appName)
            guard self.isPerch(app) else {
                return self.finish("The update isn't signed as Flockmind, so it wasn't installed.", done)
            }
            DispatchQueue.main.async {
                // Wait for a quiet moment (no card on screen), then swap.
                self.whenReady(ready) { self.install(app, newest: newest, done: done) }
            }
        }.resume()
    }

    /// Checks the download is really Perch: intact, and signed with Perch's own certificate.
    private func isPerch(_ app: URL) -> Bool {
        guard run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path]).ok else { return false }
        let requirement = run("/usr/bin/codesign", ["-d", "-r-", app.path]).output.lowercased()
        if requirement.contains("identifier \"app.perch.mac\"") && requirement.contains(pinnedCertificate) { return true }
        // Signed by Apple's Developer ID for Perch's own team (and notarized by Apple), when this build knows the team.
        guard !teamId.isEmpty else { return false }
        let rule = "=anchor apple generic and identifier \"app.perch.mac\" and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = \"\(teamId)\""
        guard run("/usr/bin/codesign", ["--verify", "--deep", "--strict", "-R", rule, app.path]).ok else { return false }
        return run("/usr/sbin/spctl", ["--assess", "--type", "execute", app.path]).ok
    }

    private func whenReady(_ ready: @escaping () -> Bool, then: @escaping () -> Void) {
        if asked || ready() { then(); return }
        status = "A new Flockmind is ready. It installs when no chat needs you, or press Check now."
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in self?.whenReady(ready, then: then) }
    }

    private func install(_ app: URL, newest: Int, done: ((String) -> Void)?) {
        let current = Bundle.main.bundleURL
        let target = current.deletingLastPathComponent().appendingPathComponent(Rename.appName)
        let old = FileManager.default.temporaryDirectory.appendingPathComponent("Flockmind-old-\(build).app")
        try? FileManager.default.removeItem(at: old)
        do {
            // Move this copy aside (it keeps running), put the new one in its place, then open it.
            try FileManager.default.moveItem(at: current, to: old)
            if current != target, FileManager.default.fileExists(atPath: target.path) { try? FileManager.default.trashItem(at: target, resultingItemURL: nil) }
            try FileManager.default.copyItem(at: app, to: target)
        } catch {
            if !FileManager.default.fileExists(atPath: current.path) { try? FileManager.default.moveItem(at: old, to: current) }
            return finish("The update couldn't be put in Applications. Flockmind will try again later.", done)
        }
        _ = run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", target.path])
        status = "Updated to build \(newest)."
        done?(status)
        let reopen = Process()
        reopen.executableURL = URL(fileURLWithPath: "/bin/sh")
        reopen.arguments = ["-c", "sleep 1; open \"\(target.path)\"; rm -rf \"\(old.path)\""]
        try? reopen.run()
        NSApp.terminate(nil)
    }

    private func finish(_ words: String, _ done: ((String) -> Void)?) {
        DispatchQueue.main.async {
            self.busy = false
            self.asked = false
            self.status = words
            done?(words)
        }
    }

    @discardableResult
    private func run(_ tool: String, _ arguments: [String]) -> (ok: Bool, output: String) {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: tool)
        task.arguments = arguments
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = pipe
        do { try task.run() } catch { return (false, "") }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        return (task.terminationStatus == 0, String(data: data, encoding: .utf8) ?? "")
    }
}
