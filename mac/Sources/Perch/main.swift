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
    /// The AI chat in front right now (kept while Perch itself is in front).
    private var front: FrontChat?
    private var lastFrontApp = ""
    private var statusItem: NSStatusItem!
    private var agents: [Agent] = []
    private var seen: [String: SeenChat] = [:]
    private var timers: [Timer] = []
    private let defaults = UserDefaults.standard
    private let stamps = ISO8601DateFormatter()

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

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = birdImage(kind: "chicken", height: 18)
        statusItem.button?.imagePosition = .imageLeft
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        loadSeen()
        if defaults.object(forKey: "pinX") != nil {
            overlay.pin = NSPoint(x: defaults.double(forKey: "pinX"), y: defaults.double(forKey: "pinY"))
        }
        // Older versions had other places for the bird: anything unknown is now "pinned".
        overlay.place = Place(rawValue: defaults.string(forKey: "place") ?? "") ?? .pinned
        overlay.view.onClick = { [weak self] in self?.openCenter() }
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

    // ---- Reading: which chat is open ----
    private func watchFront() {
        guard watcher.isAllowed, !isWatching else { return }
        isWatching = true
        watchQueue.async { [weak self] in
            guard let self = self else { return }
            let read = self.watcher.read()
            DispatchQueue.main.async {
                self.isWatching = false
                // Perch itself in front reads as nil: keep what was there before.
                if let read = read {
                    self.front = read.isAIApp ? read : nil
                    self.lastFrontApp = read.app
                    if read.isAIApp, !read.key.isEmpty { self.remember(read) }
                }
                self.refreshBird()
                self.pushCenter()
            }
        }
    }

    private func chatId(_ chat: FrontChat) -> String { chat.key }

    private func remember(_ chat: FrontChat) {
        seen[chatId(chat)] = SeenChat(title: chat.title.isEmpty ? "A chat in \(chat.app)" : chat.title, app: chat.app, lastSeen: Date())
        if seen.count > 40, let oldest = seen.min(by: { $0.value.lastSeen < $1.value.lastSeen }) { seen[oldest.key] = nil }
        var stored: [String: [String: Any]] = [:]
        for (id, chat) in seen { stored[id] = ["title": chat.title, "app": chat.app, "lastSeen": chat.lastSeen.timeIntervalSince1970] }
        defaults.set(stored, forKey: "seenChats")
    }

    private func loadSeen() {
        guard let stored = defaults.dictionary(forKey: "seenChats") as? [String: [String: Any]] else { return }
        // A chat you have not opened for a week was a passing thing: it is forgotten.
        let cutoff = Date().addingTimeInterval(-7 * 86_400)
        for (id, raw) in stored {
            guard let title = raw["title"] as? String, let app = raw["app"] as? String, let at = raw["lastSeen"] as? Double else { continue }
            let when = Date(timeIntervalSince1970: at)
            if when > cutoff { seen[id] = SeenChat(title: title, app: app, lastSeen: when) }
        }
    }

    /// What Perch read from the app in front, as text, for checking by eye.
    private func seenReport() -> String {
        guard let chat = front else { return "No AI app is in front. The app in front is \(lastFrontApp.isEmpty ? "not known yet" : lastFrontApp)." }
        var lines = [
            "App: \(chat.app) (\(chat.bundleId))",
            "Chat name Perch chose: \(chat.title.isEmpty ? "none" : chat.title)",
            "Looks busy: \(chat.looksBusy ? "yes" : "no")  Stop button: \(chat.hasStop ? "yes" : "no")",
            "Window name: \(chat.windowTitle)",
            "Page name: \(chat.pageTitle)",
            "Page address: \(chat.pagePath)",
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
        var stored = defaults.dictionary(forKey: "seenChats") ?? [:]
        stored[id] = nil
        defaults.set(stored, forKey: "seenChats")
        var given = birds
        given[id] = nil
        birds = given
        if front.map({ chatId($0) }) == id { front = nil }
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

    /// The agent the bird stands for: the chat you have open, else the busiest one on this Mac.
    private var focus: Agent? {
        if let chat = front, !chat.key.isEmpty {
            let name = chat.title.lowercased()
            if !name.isEmpty, let known = agents.first(where: { !$0.title.isEmpty && (name.contains($0.title.lowercased()) || $0.title.lowercased().contains(name)) }) { return known }
            return Agent(id: chatId(chat), title: seen[chatId(chat)]?.title ?? chat.title, project: chat.app, state: chat.looksBusy ? .thinking : .resting, step: "", lastActive: Date(), eggs: 0, helpers: 0)
        }
        let rank: (AgentState) -> Int = { state in
            switch state { case .working: return 0; case .thinking: return 1; case .finished: return 2; case .resting: return 3 }
        }
        return agents.min { (rank($0.state), -$0.lastActive.timeIntervalSince1970) < (rank($1.state), -$1.lastActive.timeIntervalSince1970) }
    }

    /// When one of the other agents finishes, the bird says so once.
    private func noticeOthers() {
        for agent in agents {
            let before = otherStates[agent.id]
            otherStates[agent.id] = agent.state
            guard let was = before, agent.id != focusId else { continue }
            let wasBusy = was == .working || was == .thinking
            if wasBusy && agent.state == .finished {
                news = "\(agent.title) just finished."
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
            // A different agent: its clocks start from what is known about it, not from the last one's.
            thinkingSince = now
            finishedAt = agent.lastActive
        }
        if agent.eggs > lastEggs { eggUntil = now.addingTimeInterval(5) }
        lastEggs = agent.eggs
        let wasBusy = lastState == .working || lastState == .thinking
        let isBusy = agent.state == .working || agent.state == .thinking
        if isBusy && !wasBusy { onItUntil = now.addingTimeInterval(2.5); thinkingSince = now }
        if agent.state == .thinking && lastState != .thinking { thinkingSince = now }
        if agent.state == .finished && lastState != .finished { finishedAt = now }
        lastState = agent.state

        let isOpenChat = agent.id.hasPrefix("front:")
        var show = BirdShow(kind: kind(of: agent.id), mood: .asleep, line: "", eggs: agent.eggs, helpers: agent.helpers, friends: [])
        show.friends = agents.filter { $0.id != agent.id && ($0.state == .working || $0.state == .thinking) }.prefix(3).map { kind(of: $0.id) }
        switch agent.state {
        case .working:
            show.mood = .working
            show.line = agent.step.isEmpty ? "Working" : agent.step
        case .thinking:
            // A long think is never one still picture: the bird goes round a few things to do.
            let waited = now.timeIntervalSince(thinkingSince)
            let round: [(Mood, String)] = [
                (.thinking, "Thinking it over"), (.peck, "Found a snack while we wait."), (.hum, "Humming a little tune."),
                (.thinking, "Still thinking it over."), (.playCatch, "Playing catch with a seed."), (.stretch, "Quick stretch. Still on it."),
                (.longWait, "This is a big one. Hang on."),
            ]
            let pick = round[Int(waited / 9) % round.count]
            show.mood = pick.0
            let minutes = Int(waited / 60)
            show.line = minutes >= 1 ? "\(pick.1) \(minutes) \(minutes == 1 ? "minute" : "minutes") so far." : pick.1
        case .finished:
            let since = now.timeIntervalSince(finishedAt)
            if since < 25 { show.mood = .done; show.line = agent.eggs > 0 ? "All done. Your turn!" : "Done. Your turn!" }
            else if since < 205 { show.mood = .waiting; show.line = "Waiting for you." }
            else { show.mood = .asleep; show.line = "Dozed off waiting for you." }
        case .resting:
            // The chat you have open and that is quiet: the bird is awake and says which chat it is.
            if isOpenChat { show.mood = .idle; show.line = agent.title } else { show.mood = .asleep }
        }
        if now < onItUntil { show.mood = .onIt; show.line = "On it!" }
        if now < eggUntil && isBusy { show.mood = .egg; show.line = "Laid an egg!" }
        if !show.line.isEmpty && show.line != agent.title && (agents.count > 1 || isOpenChat) { show.line = "\(agent.title): \(show.line)" }
        if now < newsUntil { show.line = news }
        overlay.view.show = show

        statusItem.button?.image = birdImage(kind: show.kind, height: 18)
        let busy = agents.filter { $0.state == .working || $0.state == .thinking }.count
        statusItem.button?.title = busy > 0 ? " \(busy)" : ""
    }

    // ---- The control center ----
    private func pushCenter() {
        guard center.window.isVisible else { return }
        var rows: [[String: Any]] = []
        var listed = Set<String>()
        for agent in agents {
            let mood: String
            switch agent.state {
            case .working: mood = "working"
            case .thinking: mood = "thinking"
            case .finished: mood = "done"
            case .resting: mood = "asleep"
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
        let openId = front.flatMap { $0.key.isEmpty ? nil : chatId($0) }
        for (id, chat) in seen.sorted(by: { $0.value.lastSeen > $1.value.lastSeen }) where !listed.contains(chat.title.lowercased()) {
            let isOpen = id == openId
            let busy = isOpen && (front?.looksBusy ?? false)
            var row: [String: Any] = [
                "id": id, "title": chat.title, "kind": kind(of: id), "mood": busy ? "thinking" : (isOpen ? "idle" : "asleep"),
                "updated_at": stamps.string(from: chat.lastSeen), "where": chat.app, "seen": true, "open": isOpen,
                "detail": ["steps": [], "helpers": [], "eggs": 0],
            ]
            if busy { row["task_summary"] = "Working in the open chat" }
            else { row["post_turn_summary"] = ["recent_action": isOpen ? "This is the chat you have open" : "Perch only sees a chat while it is open"] }
            rows.append(row)
        }
        center.push(["agents": rows, "info": ["access": watcher.isAllowed, "place": overlay.place.rawValue, "front": front?.title ?? "", "report": String(seenReport().prefix(3000))]])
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
        case "forget":
            if let id = message["id"] as? String { forget(id); refreshBird(); pushCenter() }
        case "copySeen":
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(seenReport(), forType: .string)
        default:
            break
        }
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
