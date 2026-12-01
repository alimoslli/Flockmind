import AppKit

// Perch for Mac. A bird that sits on your screen and shows what your AI agents are doing.
// Read only: it looks, and never sends anything to an agent.

/// A chat Perch has seen in front in an AI app. It is remembered, so it stays in the control center.
struct SeenChat {
    var title: String
    var app: String
    var lastSeen: Date
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let reader = AgentReader()
    private let overlay = Overlay()
    private let center = ControlCenter()
    private let watcher = FrontWatcher()
    private let watchQueue = DispatchQueue(label: "perch.watch", qos: .utility)
    private var isWatching = false
    private var isReading = false
    /// The chat on screen in each AI app that is running.
    private var open: [FrontChat] = []
    /// The chat in the AI app you last had in front. It stays while another kind of app is in front.
    private var frontKey = ""
    /// The agent you chose for the bird, or "" for "the chat I have open".
    private var followId = ""
    private var busyBefore: [String: Bool] = [:]
    private var busySince: [String: Date] = [:]
    private var doneAt: [String: Date] = [:]
    private var forgotten = Set<String>()
    private var front: FrontChat? { open.first { $0.key == frontKey } }
    private var statusItem: NSStatusItem!
    private var agents: [Agent] = []
    private var seen: [String: SeenChat] = [:]
    private var timers: [Timer] = []
    private let defaults = UserDefaults.standard
    private let stamps = ISO8601DateFormatter()
    private let reports = ReportReader()
    /// What each agent last reported about itself.
    private var remote: [Report] = []
    private var isFetching = false
    private var lastStep = ""
    private var stepAt = Date.distantPast

    // What the bird last saw, so it can react to a change.
    private var focusId = ""
    private var lastEggs = 0
    private var lastState: AgentState = .resting
    private var eggUntil = Date.distantPast
    private var onItUntil = Date.distantPast
    private var finishedAt = Date.distantPast
    private var thinkingSince = Date.distantPast
    // News from the other agents: said once, for a few seconds.
    private var otherStates: [String: AgentState] = [:]
    private var news = ""
    private var newsUntil = Date.distantPast
    /// When the bird last turned to a different agent: it says that agent's name for a moment, then only what it is doing.
    private var turnedAt = Date.distantPast

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = birdImage(kind: "chicken", height: 18)
        statusItem.button?.imagePosition = .imageLeft
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        loadSeen()
        followId = defaults.string(forKey: "follow") ?? ""
        if defaults.object(forKey: "pinX") != nil {
            overlay.pin = NSPoint(x: defaults.double(forKey: "pinX"), y: defaults.double(forKey: "pinY"))
        }
        // Older versions had other places for the bird: anything unknown is now "pinned".
        overlay.setUnit(defaults.string(forKey: "size") == "normal" ? 3 : 2)
        overlay.place = Place(rawValue: defaults.string(forKey: "place") ?? "") ?? .pinned
        overlay.view.onClick = { [weak self] in self?.showBirdMenu() }
        overlay.view.onMoved = { [weak self] origin in
            self?.overlay.pin = origin
            self?.defaults.set(Double(origin.x), forKey: "pinX")
            self?.defaults.set(Double(origin.y), forKey: "pinY")
        }
        center.onMessage = { [weak self] message in self?.handle(message) }
        buildMainMenu()
        NSApp.applicationIconImage = appIcon()
        openCenter()

        timers.append(Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in self?.overlay.glide() })
        timers.append(Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.overlay.view.tick += 1
            if self.overlay.view.tick % 7 == 0 { self.refreshBird() }
        })
        timers.append(Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.readAgents() })
        timers.append(Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.watchFront() })
        timers.append(Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in self?.fetchReports() })
        for timer in timers { RunLoop.main.add(timer, forMode: .common) }
        readAgents()
    }

    // ---- Reading: Claude Code on this Mac ----
    private func readAgents() {
        // One read at a time: a slow disk never stacks them up.
        guard !isReading else { return }
        isReading = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self = self else { return }
            let found = self.reader.read()
            DispatchQueue.main.async {
                self.isReading = false
                self.agents = found
                self.noticeOthers()
                self.refreshBird()
                self.pushCenter()
            }
        }
    }

    // ---- Reading: the chat on screen in every AI app ----
    private func watchFront() {
        guard watcher.isAllowed, !isWatching else { return }
        isWatching = true
        watchQueue.async { [weak self] in
            guard let self = self else { return }
            let chats = self.watcher.readAll()
            DispatchQueue.main.async {
                self.isWatching = false
                let now = Date()
                self.open = chats.filter { !$0.key.isEmpty }
                if let inFront = chats.first(where: { $0.isFront }), !inFront.key.isEmpty { self.frontKey = inFront.key }
                for chat in self.open {
                    self.remember(chat.key, title: chat.title.isEmpty ? "A chat in \(chat.app)" : chat.title, app: chat.app, opened: true)
                    let was = self.busyBefore[chat.key]
                    self.busyBefore[chat.key] = chat.looksBusy
                    if chat.looksBusy && was != true { self.busySince[chat.key] = now; self.doneAt[chat.key] = nil }
                    if !chat.looksBusy && was == true {
                        // It was working and now it isn't: it finished. Said once, whichever chat you are in.
                        self.doneAt[chat.key] = now
                        if chat.key != self.focusId {
                            self.news = "\(String((self.seen[chat.key]?.title ?? chat.title).prefix(16))) is done!"
                            self.newsUntil = now.addingTimeInterval(10)
                        }
                    }
                }
                // Chats named in an app's side list get a bird without being opened.
                for chat in chats {
                    for other in chat.listed { self.remember(other.key, title: other.title, app: chat.app, opened: false) }
                }
                self.saveSeen()
                self.refreshBird()
                self.pushCenter()
            }
        }
    }

    /// Keeps a chat as an agent. One you opened counts from now; one only named in a side list counts from when it was first seen.
    private func remember(_ id: String, title: String, app: String, opened: Bool) {
        if opened {
            forgotten.remove(id)
            seen[id] = SeenChat(title: title, app: app, lastSeen: Date())
        } else if seen[id] == nil && !forgotten.contains(id) {
            seen[id] = SeenChat(title: title, app: app, lastSeen: Date())
        } else if var known = seen[id], known.title != title {
            known.title = title
            seen[id] = known
        }
    }

    /// A chat you have not opened for a week was a passing thing: it is forgotten, and stays forgotten until you open it again.
    private func saveSeen() {
        let cutoff = Date().addingTimeInterval(-7 * 86_400)
        for (id, chat) in seen where chat.lastSeen < cutoff { seen[id] = nil; forgotten.insert(id) }
        var stored: [String: [String: Any]] = [:]
        for (id, chat) in seen { stored[id] = ["title": chat.title, "app": chat.app, "lastSeen": chat.lastSeen.timeIntervalSince1970] }
        defaults.set(stored, forKey: "seenChats")
        defaults.set(Array(forgotten.suffix(300)), forKey: "forgottenChats")
    }

    private func loadSeen() {
        forgotten = Set(defaults.stringArray(forKey: "forgottenChats") ?? [])
        guard let stored = defaults.dictionary(forKey: "seenChats") as? [String: [String: Any]] else { return }
        for (id, raw) in stored {
            guard let title = raw["title"] as? String, let app = raw["app"] as? String, let at = raw["lastSeen"] as? Double else { continue }
            seen[id] = SeenChat(title: title, app: app, lastSeen: Date(timeIntervalSince1970: at))
        }
    }

    /// A chat on screen, as an agent: thinking while it works, finished for ten minutes after, then resting.
    private func agent(for chat: FrontChat) -> Agent {
        let now = Date()
        let title = seen[chat.key]?.title ?? (chat.title.isEmpty ? "A chat in \(chat.app)" : chat.title)
        if chat.looksBusy {
            return Agent(id: chat.key, title: title, project: chat.app, state: .thinking, step: "", lastActive: busySince[chat.key] ?? now, eggs: 0, helpers: 0)
        }
        if let done = doneAt[chat.key], now.timeIntervalSince(done) < 600 {
            return Agent(id: chat.key, title: title, project: chat.app, state: .finished, step: "", lastActive: done, eggs: 0, helpers: 0)
        }
        return Agent(id: chat.key, title: title, project: chat.app, state: .resting, step: "", lastActive: now, eggs: 0, helpers: 0)
    }

    // ---- Reading: what the agents report about themselves ----
    private func fetchReports() {
        guard !isFetching else { return }
        isFetching = true
        reports.fetch { [weak self] found in
            guard let self = self else { return }
            self.isFetching = false
            if let found = found { self.remote = found }
            self.noticeOthers()
            self.refreshBird()
            self.pushCenter()
        }
    }

    /// The id a reporting agent goes by here: its chat's own key when Perch has seen that chat, so it keeps its name and bird.
    private func reportId(_ report: Report) -> String {
        seen.keys.first { $0.hasSuffix(report.id) } ?? "report:\(report.id)"
    }

    /// An agent as its own report describes it. Working goes stale after twenty minutes of silence.
    private func agent(for report: Report) -> Agent {
        let id = reportId(report)
        let title = seen[id]?.title ?? (report.project.isEmpty ? "A Claude Code agent" : "Agent in \(report.project)")
        let quiet = Date().timeIntervalSince(report.at)
        let state: AgentState
        switch report.state {
        case "needs": state = quiet < 3600 ? .needsYou : .resting
        case "working": state = quiet < 1200 ? .working : .resting
        default: state = quiet < 600 ? .finished : .resting
        }
        return Agent(id: id, title: title, project: report.project, state: state, step: report.line,
                     lastActive: state == .working ? report.since : report.at, eggs: report.eggs, helpers: report.helpers)
    }

    /// Every agent Perch knows about right now: the ones reporting, then the chats on screen, then Claude Code on this Mac.
    /// An agent's own report wins over what Perch can guess from the screen.
    private var live: [Agent] {
        let reported = remote.map { agent(for: $0) }
        var ids = Set(reported.map { $0.id })
        let chats = open.map { agent(for: $0) }.filter { ids.insert($0.id).inserted }
        let names = Set((reported + chats).map { $0.title.lowercased() })
        return reported + chats + agents.filter { !names.contains($0.title.lowercased()) }
    }

    /// What Perch read from the app in front, as text, for checking by eye.
    private func seenReport() -> String {
        guard let chat = front ?? open.first else { return "Perch sees no chat in an AI app right now. Open a chat in Claude or ChatGPT." }
        var lines = [
            "App: \(chat.app) (\(chat.bundleId))",
            "Chat name Perch chose: \(chat.title.isEmpty ? "none" : chat.title)",
            "Looks busy: \(chat.looksBusy ? "yes" : "no")  Stop button: \(chat.hasStop ? "yes" : "no")  Words changing: \(chat.isChanging ? "yes" : "no")",
            "Letters in the box you type in: \(chat.typed)  Each look takes: \(chat.tookMs) ms",
            "Window name: \(chat.windowTitle)",
            "Page name: \(chat.pageTitle)",
            "Page address: \(chat.pagePath)",
            "Other chats found in the side list: \(chat.listed.count)",
            "Links (\(chat.links.count)):",
        ]
        lines.append(contentsOf: chat.links.prefix(14).map { "- \($0.title.prefix(34)) > \($0.path.prefix(26))" })
        lines.append("Bottom of the window (\(chat.bottom.count)):")
        lines.append(contentsOf: chat.bottom.prefix(16).map { "- " + String($0.prefix(60)) })
        return lines.joined(separator: "\n")
    }

    /// Forgets a chat and gives its bird back.
    private func forget(_ id: String) {
        seen[id] = nil
        var given = birds
        given[id] = nil
        birds = given
        forgotten.insert(id)
        if followId == id { followId = ""; defaults.set("", forKey: "follow") }
        saveSeen()
    }

    // ---- One bird each: an agent keeps its bird, and no two share one until the kinds run out ----
    private var birds: [String: String] {
        get { defaults.dictionary(forKey: "birds") as? [String: String] ?? [:] }
        set { defaults.set(newValue, forKey: "birds") }
    }

    private func kind(of id: String) -> String {
        if let kind = birds[id], allSpecies[kind] != nil { return kind }
        var given = birds
        var used: [String: Int] = [:]
        for kind in given.values { used[kind, default: 0] += 1 }
        let kind = kindOrder.min { (used[$0] ?? 0, kindOrder.firstIndex(of: $0) ?? 0) < (used[$1] ?? 0, kindOrder.firstIndex(of: $1) ?? 0) } ?? "chicken"
        given[id] = kind
        birds = given
        return kind
    }

    /// The agent the bird stands for: the one you chose, else the chat you have open, else whichever is busy.
    private var focus: Agent? {
        let all = live
        if !followId.isEmpty, let chosen = all.first(where: { $0.id == followId }) { return chosen }
        if let inFront = all.first(where: { $0.id == frontKey }) { return inFront }
        let rank: (AgentState) -> Int = { state in
            switch state { case .needsYou: return 0; case .working: return 1; case .thinking: return 2; case .finished: return 3; case .resting: return 4 }
        }
        return all.min { (rank($0.state), -$0.lastActive.timeIntervalSince1970) < (rank($1.state), -$1.lastActive.timeIntervalSince1970) }
    }

    /// When one of the other agents finishes or starts needing you, the bird says so once.
    private func noticeOthers() {
        for agent in live {
            let before = otherStates[agent.id]
            otherStates[agent.id] = agent.state
            guard let was = before, was != agent.state, agent.id != focusId else { continue }
            let name = String(agent.title.prefix(16))
            if agent.state == .needsYou {
                news = "\(name) needs you!"
                newsUntil = Date().addingTimeInterval(12)
            } else if (was == .working || was == .thinking) && agent.state == .finished {
                news = "\(name) is done!"
                newsUntil = Date().addingTimeInterval(8)
            }
        }
    }

    // ---- What the bird does ----
    private func refreshBird() {
        guard let agent = focus else {
            overlay.view.show = BirdShow(kind: "chicken", mood: .asleep, line: "", eggs: 0, helpers: 0, friends: [])
            statusItem.button?.title = ""
            return
        }
        let now = Date()
        if agent.id != focusId {
            focusId = agent.id
            lastEggs = agent.eggs
            lastState = agent.state
            turnedAt = now
            // A different agent: its clocks start from what is known about it, not from the last one's.
            thinkingSince = agent.state == .thinking || agent.state == .working ? agent.lastActive : now
            lastStep = agent.step
            stepAt = now
            finishedAt = agent.lastActive
        }
        // Agents seen on screen or reporting say when they started; the ones read from this Mac's files don't.
        let isOpenChat = !agents.contains { $0.id == agent.id }
        if agent.step != lastStep { lastStep = agent.step; stepAt = now }
        if agent.eggs > lastEggs { eggUntil = now.addingTimeInterval(5) }
        lastEggs = agent.eggs
        let wasBusy = lastState == .working || lastState == .thinking
        let isBusy = agent.state == .working || agent.state == .thinking
        if isBusy && !wasBusy { onItUntil = now.addingTimeInterval(2.5); thinkingSince = isOpenChat ? agent.lastActive : now }
        if agent.state == .thinking && lastState != .thinking { thinkingSince = isOpenChat ? agent.lastActive : now }
        if agent.state == .finished && lastState != .finished { finishedAt = isOpenChat ? agent.lastActive : now }
        lastState = agent.state

        var show = BirdShow(kind: kind(of: agent.id), mood: .asleep, line: "", eggs: agent.eggs, helpers: agent.helpers, friends: [])
        show.friends = live.filter { $0.id != agent.id && ($0.state == .working || $0.state == .thinking) }.prefix(3).map { kind(of: $0.id) }
        switch agent.state {
        case .needsYou:
            show.mood = .needsYou
            show.line = "I need your OK"
        case .working where now.timeIntervalSince(stepAt) < 7:
            // A fresh step: say it for a few seconds, then go back to keeping busy.
            show.mood = .working
            show.line = agent.step.isEmpty ? "Working" : agent.step
        case .working, .thinking:
            // A long wait is never one still picture: the bird goes round a few things to do.
            let waited = now.timeIntervalSince(thinkingSince)
            let round: [(Mood, String)] = [
                (.thinking, "Thinking"), (.peck, "Snack break"), (.hum, "Humming a tune"),
                (.thinking, "Still thinking"), (.playCatch, "Playing catch"), (.stretch, "Quick stretch"),
                (.longWait, "Big one. Hang on."),
            ]
            let pick = round[Int(waited / 9) % round.count]
            show.mood = pick.0
            let minutes = Int(waited / 60)
            // Every other turn of the round it says how long it has been instead.
            show.line = minutes >= 1 && Int(waited / 9) % 2 == 1 ? "\(minutes) \(minutes == 1 ? "minute" : "minutes") so far" : pick.1
        case .finished:
            let since = now.timeIntervalSince(finishedAt)
            if since < 25 { show.mood = .done; show.line = "Done. Your turn!" }
            else if since < 205 { show.mood = .waiting; show.line = "Waiting for you" }
            else { show.mood = .asleep; show.line = "" }
        case .resting:
            // The chat you have open and that is quiet: the bird is awake and says which chat it is.
            if agent.id.hasPrefix("front:") && open.contains(where: { $0.key == agent.id }) { show.mood = .idle } else { show.mood = .asleep }
        }
        if now < onItUntil { show.mood = .onIt; show.line = "On it!" }
        if now < eggUntil && isBusy { show.mood = .egg; show.line = "Laid an egg!" }
        // A short line only: what is happening. The agent's name shows for three seconds when the bird turns to it.
        if now.timeIntervalSince(turnedAt) < 3 && now >= onItUntil { show.line = String(agent.title.prefix(26)) }
        if now < newsUntil { show.line = news }
        overlay.view.show = show

        statusItem.button?.image = birdImage(kind: show.kind, height: 18)
        let busy = live.filter { $0.state == .working || $0.state == .thinking }.count
        statusItem.button?.title = busy > 0 ? " \(busy)" : ""
    }

    // ---- The control center ----
    private func pushCenter() {
        guard center.window.isVisible else { return }
        var rows: [[String: Any]] = []
        var listed = Set<String>()
        var covered = Set<String>()
        for report in remote {
            let agent = self.agent(for: report)
            covered.insert(agent.id)
            listed.insert(agent.title.lowercased())
            let mood: String
            switch agent.state {
            case .needsYou: mood = "needs"
            case .working, .thinking: mood = "working"
            case .finished: mood = "done"
            case .resting: mood = "asleep"
            }
            let helper: [String: Any] = ["job": "A helper", "type": "helper", "plain": "Working", "detail": "", "working": true, "steps": 0]
            var row: [String: Any] = [
                "id": agent.id, "title": agent.title, "kind": kind(of: agent.id), "mood": mood,
                "updated_at": stamps.string(from: report.at), "where": report.isCloud ? "Claude Code, in the cloud" : "Claude Code, on a computer",
                "open": open.contains { $0.key == agent.id },
                "detail": ["steps": agent.step.isEmpty ? [] : [["at": stamps.string(from: report.at), "plain": agent.step, "detail": ""]],
                           "helpers": Array(repeating: helper, count: min(agent.helpers, 6)), "eggs": agent.eggs, "total": report.total > 0 ? report.total as Any : NSNull()],
            ]
            switch agent.state {
            case .needsYou: row["post_turn_summary"] = ["needs_action": "It needs your OK"]
            case .working, .thinking: row["task_summary"] = agent.step.isEmpty ? "Working" : agent.step
            case .finished: row["post_turn_summary"] = ["recent_action": "Finished. Your turn"]
            case .resting: row["post_turn_summary"] = ["recent_action": "Quiet"]
            }
            rows.append(row)
        }
        for agent in agents where !listed.contains(agent.title.lowercased()) {
            let mood: String
            switch agent.state {
            case .working: mood = "working"
            case .thinking: mood = "thinking"
            case .finished: mood = "done"
            case .resting: mood = "asleep"
            case .needsYou: mood = "needs"
            }
            var row: [String: Any] = [
                "id": agent.id, "title": agent.title, "kind": kind(of: agent.id), "mood": mood,
                "updated_at": stamps.string(from: agent.lastActive), "where": "Claude Code on this Mac",
                "detail": ["steps": agent.step.isEmpty ? [] : [["at": stamps.string(from: agent.lastActive), "plain": agent.step, "detail": ""]], "helpers": [], "eggs": agent.eggs],
            ]
            if agent.state == .working || agent.state == .thinking { row["task_summary"] = agent.step.isEmpty ? "Working" : agent.step }
            else if !agent.step.isEmpty { row["post_turn_summary"] = ["recent_action": "Last step: \(agent.step)"] }
            rows.append(row)
            listed.insert(agent.title.lowercased())
        }
        for (id, chat) in seen.sorted(by: { $0.value.lastSeen > $1.value.lastSeen }) where !covered.contains(id) && !listed.contains(chat.title.lowercased()) {
            let onScreen = open.first { $0.key == id }
            let busy = onScreen?.looksBusy ?? false
            let justDone = !busy && onScreen != nil && (doneAt[id].map { Date().timeIntervalSince($0) < 600 } ?? false)
            var row: [String: Any] = [
                "id": id, "title": chat.title, "kind": kind(of: id),
                "mood": busy ? "thinking" : (justDone ? "done" : (onScreen != nil ? "idle" : "asleep")),
                "updated_at": stamps.string(from: chat.lastSeen), "where": chat.app, "seen": true, "open": onScreen != nil,
                "detail": ["steps": [], "helpers": [], "eggs": 0],
            ]
            if busy { row["task_summary"] = "Working right now" }
            else if justDone { row["post_turn_summary"] = ["recent_action": "Finished. Your turn"] }
            else { row["post_turn_summary"] = ["recent_action": onScreen != nil ? "On screen and quiet" : "Not on screen right now"] }
            rows.append(row)
        }
        center.push(["agents": rows, "info": ["access": watcher.isAllowed, "place": overlay.place.rawValue, "front": front?.title ?? "", "report": String(seenReport().prefix(3000)), "reports": reports.status, "hasKey": !reports.key.isEmpty, "size": defaults.string(forKey: "size") == "normal" ? "normal" : "small"]])
    }

    private func handle(_ message: [String: Any]) {
        switch message["type"] as? String {
        case "ready":
            pushCenter()
        case "bird":
            guard let id = message["id"] as? String, let kind = message["kind"] as? String, allSpecies[kind] != nil else { return }
            var given = birds
            let mine = given[id] ?? "chicken"
            // Someone else has that bird: they swap, so there are still no twins.
            if let other = given.first(where: { $0.key != id && $0.value == kind }) { given[other.key] = mine }
            given[id] = kind
            birds = given
            refreshBird()
            pushCenter()
        case "place":
            if let raw = message["place"] as? String, let place = Place(rawValue: raw) { setPlace(place) }
        case "access":
            watcher.ask()
        case "size":
            let size = (message["size"] as? String) == "normal" ? "normal" : "small"
            defaults.set(size, forKey: "size")
            overlay.setUnit(size == "normal" ? 3 : 2)
            pushCenter()
        case "key":
            reports.saveKey(message["key"] as? String ?? "")
            remote = []
            fetchReports()
            pushCenter()
        case "forget":
            if let id = message["id"] as? String { forget(id); refreshBird(); pushCenter() }
        case "follow":
            setFollow(message["id"] as? String ?? "")
        case "copySeen":
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(seenReport(), forType: .string)
        default:
            break
        }
    }

    /// Clicking the bird: choose which agent it shows, or open the control center.
    private func showBirdMenu() {
        let menu = NSMenu()
        let header = NSMenuItem(title: "Show on the bird", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        let auto = NSMenuItem(title: "The chat I have open", action: #selector(pickFollow(_:)), keyEquivalent: "")
        auto.target = self
        auto.representedObject = ""
        auto.state = followId.isEmpty ? .on : .off
        menu.addItem(auto)
        for agent in live.prefix(12) {
            let label: String
            switch agent.state {
            case .working, .thinking: label = "Working now"
            case .finished: label = "Finished"
            case .resting: label = "Quiet"
            case .needsYou: label = "Needs you"
            }
            let item = NSMenuItem(title: "\(agent.title)  ·  \(label)", action: #selector(pickFollow(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = agent.id
            item.image = birdImage(kind: kind(of: agent.id), height: 20)
            item.state = followId == agent.id ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let open = NSMenuItem(title: "Open the control center", action: #selector(openCenter), keyEquivalent: "")
        open.target = self
        menu.addItem(open)
        menu.popUp(positioning: nil, at: NSPoint(x: 16, y: BirdView.bubbleHeight + 6), in: overlay.view)
    }

    @objc private func pickFollow(_ sender: NSMenuItem) { setFollow(sender.representedObject as? String ?? "") }

    private func setFollow(_ id: String) {
        followId = id
        defaults.set(id, forKey: "follow")
        refreshBird()
    }

    @objc private func openCenter() {
        center.show()
        pushCenter()
    }

    private func setPlace(_ place: Place) {
        overlay.place = place
        defaults.set(place.rawValue, forKey: "place")
        pushCenter()
    }

    // ---- Menus: the small bird at the top of the screen, the Dock, and Cmd+Q ----
    private let placeNames: [(Place, String)] = [(.pinned, "Pinned where I put it"), (.cursor, "Follows my cursor"), (.hidden, "Hidden")]

    private func placeItems() -> [NSMenuItem] {
        placeNames.map { place, title in
            let item = NSMenuItem(title: title, action: #selector(pickPlace(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = place.rawValue
            item.state = overlay.place == place ? .on : .off
            return item
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let open = NSMenuItem(title: "Open Perch", action: #selector(openCenter), keyEquivalent: "")
        open.target = self
        menu.addItem(open)
        menu.addItem(.separator())
        let header = NSMenuItem(title: "The bird", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        for item in placeItems() { menu.addItem(item) }
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit Perch", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
    }

    @objc private func pickPlace(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let place = Place(rawValue: raw) else { return }
        setPlace(place)
    }

    /// Clicking the Dock icon brings the control center back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openCenter()
        return true
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        for item in placeItems() { menu.addItem(item) }
        return menu
    }

    /// The menu at the top of the screen while Perch is in front, so Cmd+Q, copy and paste work like any app.
    private func buildMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appMenu = NSMenu()
        let open = NSMenuItem(title: "Open Perch", action: #selector(openCenter), keyEquivalent: "o")
        open.target = self
        appMenu.addItem(open)
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: "Quit Perch", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        appItem.submenu = appMenu
        NSApp.mainMenu = main
    }

    @objc private func quit() { NSApp.terminate(nil) }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
