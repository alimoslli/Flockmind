import AppKit

// Perch for Mac. A bird that sits on your screen and shows what your AI agents are doing.
// Read only: it looks, and never sends anything to an agent.

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let reader = AgentReader()
    private let overlay = Overlay()
    private let home = HomeWindow()
    private var statusItem: NSStatusItem!
    private var agents: [Agent] = []
    private var timers: [Timer] = []
    private let defaults = UserDefaults.standard

    // What the bird last saw, so it can react to a change.
    private var focusId = ""
    private var lastEggs = 0
    private var lastState: AgentState = .resting
    private var eggUntil = Date.distantPast
    private var onItUntil = Date.distantPast
    private var finishedAt = Date.distantPast
    private var thinkingSince = Date.distantPast

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = birdImage(kind: "chicken", height: 18)
        statusItem.button?.imagePosition = .imageLeft
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        overlay.place = Place(rawValue: defaults.string(forKey: "place") ?? "") ?? .cursor
        overlay.view.onClick = { [weak self] in self?.home.show() }
        home.setPlace(overlay.place)
        home.onPlace = { [weak self] place in self?.setPlace(place) }
        home.onQuit = { NSApp.terminate(nil) }
        buildMainMenu()
        NSApp.applicationIconImage = appIcon()
        openHome()

        timers.append(Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in self?.overlay.glide() })
        timers.append(Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.overlay.view.tick += 1
            if self.overlay.view.tick % 7 == 0 { self.refreshBird() }
        })
        timers.append(Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.readAgents() })
        for timer in timers { RunLoop.main.add(timer, forMode: .common) }
        readAgents()
    }

    private var isReading = false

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
                self.giveBirds()
                self.refreshBird()
                if self.home.window.isVisible { self.home.update(agents: found) { [weak self] agent in self?.kind(of: agent) ?? "chicken" } }
            }
        }
    }

    // ---- One bird each: no two agents share one until there are more agents than kinds ----
    private var birds: [String: String] {
        get { defaults.dictionary(forKey: "birds") as? [String: String] ?? [:] }
        set { defaults.set(newValue, forKey: "birds") }
    }

    private func giveBirds() {
        var given = birds
        var used: [String: Int] = [:]
        for agent in agents { if let kind = given[agent.id], allSpecies[kind] != nil { used[kind, default: 0] += 1 } }
        for agent in agents where given[agent.id] == nil || allSpecies[given[agent.id] ?? ""] == nil {
            let kind = kindOrder.min { (used[$0] ?? 0, kindOrder.firstIndex(of: $0) ?? 0) < (used[$1] ?? 0, kindOrder.firstIndex(of: $1) ?? 0) } ?? "chicken"
            given[agent.id] = kind
            used[kind, default: 0] += 1
        }
        birds = given
    }

    private func kind(of agent: Agent) -> String { birds[agent.id] ?? "chicken" }

    /// The agent the bird stands for: the busiest one, else the one that last did anything.
    private var focus: Agent? {
        let rank: (AgentState) -> Int = { state in
            switch state { case .working: return 0; case .thinking: return 1; case .finished: return 2; case .resting: return 3 }
        }
        return agents.min { (rank($0.state), -$0.lastActive.timeIntervalSince1970) < (rank($1.state), -$1.lastActive.timeIntervalSince1970) }
    }

    // ---- What the bird does ----
    private func refreshBird() {
        guard let agent = focus else {
            overlay.view.show = BirdShow(kind: "chicken", mood: .asleep, line: "", eggs: 0, helpers: 0)
            statusItem.button?.title = ""
            return
        }
        let now = Date()
        if agent.id != focusId {
            focusId = agent.id
            lastEggs = agent.eggs
            lastState = agent.state
        }
        if agent.eggs > lastEggs { eggUntil = now.addingTimeInterval(5) }
        lastEggs = agent.eggs
        let wasBusy = lastState == .working || lastState == .thinking
        let isBusy = agent.state == .working || agent.state == .thinking
        if isBusy && !wasBusy { onItUntil = now.addingTimeInterval(2.5); thinkingSince = now }
        if agent.state == .thinking && lastState != .thinking { thinkingSince = now }
        if agent.state == .finished && lastState != .finished { finishedAt = now }
        lastState = agent.state

        var show = BirdShow(kind: kind(of: agent), mood: .asleep, line: "", eggs: agent.eggs, helpers: agent.helpers)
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
            show.mood = .asleep
        }
        if now < onItUntil { show.mood = .onIt; show.line = "On it!" }
        if now < eggUntil && isBusy { show.mood = .egg; show.line = "Laid an egg!" }
        if !show.line.isEmpty && agents.count > 1 { show.line = "\(agent.title): \(show.line)" }
        overlay.view.show = show

        statusItem.button?.image = birdImage(kind: show.kind, height: 18)
        let busy = agents.filter { $0.state == .working || $0.state == .thinking }.count
        statusItem.button?.title = busy > 0 ? " \(busy)" : ""
    }

    // ---- The menu: every agent in a few plain words ----
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let plain: (String) -> NSMenuItem = { title in
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.isEnabled = false
            return item
        }
        if agents.isEmpty {
            menu.addItem(plain("No Claude Code agents on this Mac in the last two days."))
        }
        for agent in agents {
            let label: String
            switch agent.state {
            case .working: label = "Working now"
            case .thinking: label = "Thinking"
            case .finished: label = "Finished"
            case .resting: label = "Resting"
            }
            let item = NSMenuItem(title: "\(agent.title)  ·  \(label)", action: nil, keyEquivalent: "")
            item.image = birdImage(kind: kind(of: agent), height: 20)
            let sub = NSMenu()
            if !agent.step.isEmpty { sub.addItem(plain(agent.state == .working ? agent.step : "Last step: \(agent.step)")) }
            sub.addItem(plain("Lives in Claude Code on this Mac."))
            sub.addItem(plain(agent.state == .working || agent.state == .thinking ? "Working right now." : "Last worked \(ago(agent.lastActive))."))
            if agent.eggs > 0 { sub.addItem(plain(agent.eggs == 1 ? "1 task finished." : "\(agent.eggs) tasks finished.")) }
            if agent.helpers > 0 { sub.addItem(plain(agent.helpers == 1 ? "1 helper out." : "\(agent.helpers) helpers out.")) }
            sub.addItem(.separator())
            for kind in kindOrder {
                guard let s = allSpecies[kind] else { continue }
                let pick = NSMenuItem(title: s.name, action: #selector(pickBird(_:)), keyEquivalent: "")
                pick.target = self
                pick.image = birdImage(kind: kind, height: 20)
                pick.representedObject = [agent.id, kind]
                pick.state = self.kind(of: agent) == kind ? .on : .off
                sub.addItem(pick)
            }
            item.submenu = sub
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(plain("Where the bird sits"))
        let open = NSMenuItem(title: "Open Perch", action: #selector(openHome), keyEquivalent: "")
        open.target = self
        menu.insertItem(open, at: 0)
        menu.insertItem(.separator(), at: 1)
        for (place, title) in [(Place.cursor, "By my cursor"), (Place.top, "Top of the screen"), (Place.corner, "Bottom right corner"), (Place.hidden, "Hidden")] {
            let item = NSMenuItem(title: title, action: #selector(pickPlace(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = place.rawValue
            item.state = overlay.place == place ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(plain("Read only. Perch never sends anything to an agent."))
        let quit = NSMenuItem(title: "Quit Perch", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
    }

    @objc private func pickBird(_ sender: NSMenuItem) {
        guard let pair = sender.representedObject as? [String], pair.count == 2 else { return }
        var given = birds
        let mine = given[pair[0]] ?? "chicken"
        // Someone else has that bird: they swap, so there are still no twins.
        if let other = agents.first(where: { $0.id != pair[0] && given[$0.id] == pair[1] }) { given[other.id] = mine }
        given[pair[0]] = pair[1]
        birds = given
        refreshBird()
    }

    @objc private func pickPlace(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let place = Place(rawValue: raw) else { return }
        setPlace(place)
    }

    private func setPlace(_ place: Place) {
        overlay.place = place
        defaults.set(place.rawValue, forKey: "place")
        home.setPlace(place)
    }

    @objc private func openHome() {
        home.update(agents: agents) { [weak self] agent in self?.kind(of: agent) ?? "chicken" }
        home.show()
    }

    /// Clicking the Dock icon brings the Perch window back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openHome()
        return true
    }

    /// Right-clicking the Dock icon: the same few controls.
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        for (place, title) in [(Place.cursor, "Bird by my cursor"), (Place.top, "Bird at the top of the screen"), (Place.corner, "Bird in the bottom right corner"), (Place.hidden, "Hide the bird")] {
            let item = NSMenuItem(title: title, action: #selector(pickPlace(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = place.rawValue
            item.state = overlay.place == place ? .on : .off
            menu.addItem(item)
        }
        return menu
    }

    /// The menu at the top of the screen while Perch is in front, so Cmd+Q works like any app.
    private func buildMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appMenu = NSMenu()
        let open = NSMenuItem(title: "Open Perch", action: #selector(openHome), keyEquivalent: "o")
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
