import AppKit

// Perch for Mac. A chicken on a branch at the edge of your screen that shows what your AI agents are doing.
// Read only: it looks, and never sends anything to an agent.
//
// What it shows, one thing at a time:
//   - just the bird, napping, when nothing is happening;
//   - two or three words on a sign while an agent works, with eggs for finished tasks and small birds for helpers;
//   - a card for three things only: an agent needs your OK, an agent finished, and what happened while you were away.

/// A chat Perch has seen in an AI app. It is remembered, so it stays in the control center.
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
    private let reports = ReportReader()
    private let flock = FlockPanel()
    private let updater = Updater()
    private let watchQueue = DispatchQueue(label: "perch.watch", qos: .utility)
    private let defaults = UserDefaults.standard
    private let stamps = ISO8601DateFormatter()
    private var statusItem: NSStatusItem!
    private var timers: [Timer] = []
    private var isWatching = false
    private var isReading = false
    private var isFetching = false

    // What Perch knows, from three places.
    /// Claude Code on this Mac, read from its own files.
    private var agents: [Agent] = []
    /// What each agent last reported about itself (the Perch plug-in).
    /// Every report Perch has received, kept on this Mac, newest per chat. The Perch service only remembers chats
    /// that are busy right now, so Perch keeps its own memory: a chat that finished an hour ago is still known.
    private var remote: [Report] = []
    /// The chat on screen in each AI app that is running.
    private var open: [FrontChat] = []
    private var seen: [String: SeenChat] = [:]
    private var forgotten = Set<String>()

    /// The chat in the AI app you last had in front.
    private var frontKey = ""
    /// The agent you chose for the bird, or "" for "the chat I have open".
    private var followId = ""
    private var busyBefore: [String: Bool] = [:]
    private var busySince: [String: Date] = [:]
    private var doneAt: [String: Date] = [:]

    // What the bird last saw of the agent it stands for, so it can react to a change.
    private var focusId = ""
    private var lastState: AgentState = .resting
    private var lastEggs = 0
    private var lastStep = ""
    private var stepAt = Date.distantPast
    private var busyFrom = Date.distantPast
    private var onItUntil = Date.distantPast
    private var eggUntil = Date.distantPast
    private var turnedAt = Date.distantPast

    // Cards. Never two at once: needs your OK first, then what happened while you were away, then done.
    private var states: [String: AgentState] = [:]
    private var doneCard: Card?
    private var awayCard: Card?
    /// What every agent was doing when you went away, to tell you what changed.
    private var awaySnapshot: [String: (state: AgentState, eggs: Int)]?
    /// Needs-your-OK cards you already acted on, so they don't come straight back.
    private var handled = Set<String>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = birdImage(kind: "chicken", height: 18)
        statusItem.button?.imagePosition = .imageLeft
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        loadSeen()
        loadReports()
        followId = defaults.string(forKey: "follow") ?? ""
        overlay.setUnit(defaults.string(forKey: "size") == "small" ? 2 : 3)
        if defaults.object(forKey: "edgeY") != nil { overlay.edgeY = CGFloat(defaults.double(forKey: "edgeY")) }
        // Older versions had other places for the bird: anything unknown is now "pinned".
        overlay.place = Place(rawValue: defaults.string(forKey: "place") ?? "") ?? .pinned
        overlay.view.onBird = { [weak self] in self?.toggleFlock() }
        overlay.view.onFriend = { [weak self] id in self?.follow(id) }
        flock.view.onPick = { [weak self] id in self?.follow(id); self?.flock.hide() }
        flock.view.onOpen = { [weak self] id in self?.flock.hide(); self?.openChat(id) }
        flock.view.onFollowFront = { [weak self] in self?.follow(""); self?.flock.hide() }
        flock.view.onCenter = { [weak self] in self?.flock.hide(); self?.openCenter() }
        flock.view.onFixAccess = { [weak self] in self?.flock.hide(); self?.fixAccess() }
        flock.view.onRename = { [weak self] id in self?.rename(id) }
        overlay.view.onCardButton = { [weak self] card in self?.pressed(card) }
        overlay.view.onMoved = { [weak self] origin in
            self?.overlay.edgeY = origin.y
            self?.defaults.set(Double(origin.y), forKey: "edgeY")
        }
        center.onMessage = { [weak self] message in self?.handle(message) }
        buildMainMenu()
        NSApp.applicationIconImage = appIcon()
        // The Perch window opens by itself only the first time; after that the bird is the way in.
        if !defaults.bool(forKey: "welcomed") { defaults.set(true, forKey: "welcomed"); openCenter() }

        timers.append(Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.overlay.view.tick += 1
            if self.flock.isShown { self.flock.view.tick = self.overlay.view.tick }
            if self.overlay.view.tick % 4 == 0 { self.refreshBird() }
        })
        timers.append(Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.readAgents() })
        timers.append(Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.watchFront() })
        // Switching apps changes the bird at once, not on the next look.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            self?.watchFront()
        }
        timers.append(Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in self?.fetchReports() })
        timers.append(Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.watchAway() })
        // Perch keeps itself up to date: soon after it opens, then every three hours.
        timers.append(Timer.scheduledTimer(withTimeInterval: 3 * 3600, repeats: true) { [weak self] _ in self?.checkForUpdate() })
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in self?.checkForUpdate() }
        for timer in timers { RunLoop.main.add(timer, forMode: .common) }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.overlay.settle() }
        readAgents()
        fetchReports()
        // Asked once: following the chat you're on needs the Mac's permission.
        if watchScreen && !watcher.isAllowed && !defaults.bool(forKey: "askedAccess") {
            defaults.set(true, forKey: "askedAccess")
            watcher.ask()
        }
    }

    // ---- Reading: Claude Code on this Mac ----
    private func readAgents() {
        guard !isReading else { return }
        isReading = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self = self else { return }
            let found = self.reader.read()
            DispatchQueue.main.async {
                self.isReading = false
                self.agents = found
                self.afterNews()
            }
        }
    }

    // ---- Reading: what the agents report about themselves ----
    private func fetchReports() {
        guard !isFetching else { return }
        isFetching = true
        reports.fetch { [weak self] found in
            guard let self = self else { return }
            self.isFetching = false
            if let found = found { self.mergeReports(found) }
            self.afterNews()
        }
    }

    // ---- Reading: the chat on screen in every AI app ----
    /// Watching the screen tells Perch only which chat you have open (never whether it is working). It is the only
    /// part that needs a Mac permission; everything else comes from the chats' own reports.
    /// On unless you turned it off: now that it only reads the open chat's address, it is light, and signed builds keep
    /// the permission across updates.
    private var watchScreen: Bool { defaults.object(forKey: "watchScreen") == nil ? true : defaults.bool(forKey: "watchScreen") }

    private func watchFront() {
        guard watchScreen, watcher.isAllowed, !isWatching else { return }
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
                    if !chat.looksBusy && was == true { self.doneAt[chat.key] = now }
                }
                // Chats named in an app's side list get a bird without being opened.
                for chat in chats {
                    for other in chat.listed { self.remember(other.key, title: other.title, app: chat.app, opened: false) }
                }
                self.saveSeen()
                self.afterNews()
            }
        }
    }

    /// Something was read: see what changed, then show it.
    private func afterNews() {
        noticeChanges()
        refreshBird()
        pushCenter()
    }

    // ---- Remembering what every chat reported ----
    private func mergeReports(_ found: [Report]) {
        var byId = Dictionary(remote.map { ($0.id, $0) }, uniquingKeysWith: { a, b in a.at > b.at ? a : b })
        for report in found where (byId[report.id]?.at ?? .distantPast) <= report.at {
            var next = report
            // A report without a name keeps the name an earlier one gave.
            if next.title.isEmpty, let old = byId[report.id] { next.title = old.title }
            byId[report.id] = next
        }
        // A chat not heard from for a week is forgotten.
        let cutoff = Date().addingTimeInterval(-7 * 86_400)
        remote = byId.values.filter { $0.at > cutoff }.sorted { $0.at > $1.at }
        if let data = try? JSONEncoder().encode(remote) { defaults.set(data, forKey: "reports") }
    }

    private func loadReports() {
        guard let data = defaults.data(forKey: "reports"), let stored = try? JSONDecoder().decode([Report].self, from: data) else { return }
        remote = stored
    }

    // ---- Remembering chats, and forgetting the ones you stop opening ----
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

    /// A chat you have not opened for a week was a passing thing: it is forgotten until you open it again.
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

    private func forget(_ id: String) {
        seen[id] = nil
        var given = birds
        given[id] = nil
        birds = given
        forgotten.insert(id)
        if followId == id { followId = ""; defaults.set("", forKey: "follow") }
        saveSeen()
    }

    // ---- Every agent, from the best source Perch has for it ----
    /// The id a reporting agent goes by here: its chat's own key when Perch has seen that chat, so it keeps its name and bird.
    private func reportId(_ report: Report) -> String {
        seen.keys.first { $0.hasSuffix(report.id) } ?? "report:\(report.id)"
    }

    /// An agent as its own report describes it. Working goes stale after twenty minutes of silence.
    private func agent(for report: Report) -> Agent {
        let id = reportId(report)
        let title = seen[id]?.title ?? (!report.title.isEmpty ? report.title : (report.project.isEmpty ? "A Claude Code chat" : "A chat in \(report.project)"))
        let quiet = Date().timeIntervalSince(report.at)
        let state: AgentState
        // Working: a step in the last minute and a half. Thinking: still on its turn but quiet (writing or thinking).
        // A turn silent for fifteen minutes has stopped somewhere: idle. Done: its turn ended, your turn, for half an
        // hour; then idle. Needs you: until it is answered (or an hour).
        switch report.state {
        case "needs": state = quiet < 3600 ? .needsYou : .resting
        case "working": state = quiet < 90 ? .working : (quiet < 900 ? .thinking : .resting)
        default: state = quiet < 1800 ? .finished : .resting
        }
        return Agent(id: id, title: title, project: report.project, state: state, step: report.line,
                     lastActive: state == .working || state == .thinking ? report.since : report.at, eggs: report.eggs, helpers: report.helpers,
                     task: state == .working || state == .thinking || state == .needsYou ? report.task : "",
                     jobs: state == .working || state == .thinking ? report.jobs : [])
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

    /// Names you gave chats in the flock, by chat.
    private var names: [String: String] {
        get { defaults.dictionary(forKey: "names") as? [String: String] ?? [:] }
        set { defaults.set(newValue, forKey: "names") }
    }

    /// Every agent Perch knows about right now. An agent's own report wins over what Perch can guess from the screen.
    private var live: [Agent] {
        let given = names
        return everyAgent.map { agent in
            var named = agent
            if let name = given[agent.id], !name.isEmpty { named.title = name }
            return named
        }
    }

    private var everyAgent: [Agent] {
        let reported = remote.map { agent(for: $0) }
        var ids = Set(reported.map { $0.id })
        let chats = open.map { agent(for: $0) }.filter { ids.insert($0.id).inserted }
        let names = Set((reported + chats).map { $0.title.lowercased() })
        return reported + chats + agents.filter { !names.contains($0.title.lowercased()) }
    }

    /// The agent the bird stands for: the one you chose, else the chat you have open, else whichever is busiest.
    private var focus: Agent? {
        let all = live
        if !followId.isEmpty, let chosen = all.first(where: { $0.id == followId }) { return chosen }
        if watchScreen, let inFront = all.first(where: { $0.id == frontKey }) { return inFront }
        let rank: (AgentState) -> Int = { state in
            switch state { case .needsYou: return 0; case .working: return 1; case .thinking: return 2; case .finished: return 3; case .resting: return 4 }
        }
        // The bird only ever stands for a chat used in the last twelve hours.
        let recent = all.filter { $0.state != .resting || Date().timeIntervalSince($0.lastActive) < 12 * 3600 }
        return recent.min { (rank($0.state), -$0.lastActive.timeIntervalSince1970) < (rank($1.state), -$1.lastActive.timeIntervalSince1970) }
    }

    // ---- One bird each ----
    private var birds: [String: String] {
        get { defaults.dictionary(forKey: "birds") as? [String: String] ?? [:] }
        set { defaults.set(newValue, forKey: "birds") }
    }

    private func kind(of id: String) -> String {
        if let kind = birds[id], allSpecies[kind] != nil { return kind }
        var given = birds
        var used: [String: Int] = [:]
        for kind in given.values { used[kind, default: 0] += 1 }
        // The rare bird is never handed out by itself: it is earned (it hatches from your 100th finished task).
        let kind = kindOrder.filter { allSpecies[$0]?.rare != true }.min { (used[$0] ?? 0, kindOrder.firstIndex(of: $0) ?? 0) < (used[$1] ?? 0, kindOrder.firstIndex(of: $1) ?? 0) } ?? "chicken"
        given[id] = kind
        birds = given
        return kind
    }

    private func short(_ title: String, _ count: Int = 18) -> String { title.count > count ? String(title.prefix(count - 1)) + "…" : title }

    // ---- Cards ----
    /// An agent just finished: one card, for a few seconds.
    private func noticeChanges() {
        for agent in live {
            let before = states[agent.id]
            states[agent.id] = agent.state
            guard let was = before, was != agent.state else { continue }
            if agent.state != .needsYou { handled.remove(agent.id) }
            if (was == .working || was == .thinking || was == .needsYou) && agent.state == .finished {
                let tasks = agent.eggs == 1 ? "1 task finished" : "\(agent.eggs) tasks finished"
                doneCard = Card(kind: .done, agentId: agent.id, bird: kind(of: agent.id), title: "\(short(agent.title)) is done",
                                lines: agent.eggs > 0 ? [(bird: nil, text: tasks)] : [], button: "Go to its chat", until: Date().addingTimeInterval(4.5))
            }
        }
    }

    /// Notices when you go away and when you come back. Away is thirty minutes without touching the Mac
    /// (which covers a locked or sleeping Mac too). Coming back shows one card with what changed.
    private func watchAway() {
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        if idle >= 1800 && awaySnapshot == nil {
            var snapshot: [String: (state: AgentState, eggs: Int)] = [:]
            for agent in live { snapshot[agent.id] = (state: agent.state, eggs: agent.eggs) }
            awaySnapshot = snapshot
        } else if idle < 20, let before = awaySnapshot {
            awaySnapshot = nil
            var lines: [(bird: String?, text: String)] = []
            // What needs you first, then what finished, then what is still going.
            for agent in live where agent.state == .needsYou { lines.append((bird: kind(of: agent.id), text: "\(short(agent.title)) needs you")) }
            for agent in live where agent.state == .finished || (agent.state == .resting && (before[agent.id]?.state == .working || before[agent.id]?.state == .thinking)) {
                let gained = agent.eggs - (before[agent.id]?.eggs ?? agent.eggs)
                lines.append((bird: kind(of: agent.id), text: gained > 0 ? "\(short(agent.title)) finished \(gained == 1 ? "1 task" : "\(gained) tasks")" : "\(short(agent.title)) is done"))
            }
            for agent in live where agent.state == .working || agent.state == .thinking { lines.append((bird: kind(of: agent.id), text: "\(short(agent.title)) is still working")) }
            if !lines.isEmpty {
                awayCard = Card(kind: .away, agentId: "", bird: nil, title: "While you were away", lines: Array(lines.prefix(3)), button: "Got it", until: nil)
                doneCard = nil
            }
        }
    }

    /// The one card to show now, if any.
    private func currentCard() -> Card? {
        if let needy = live.first(where: { $0.state == .needsYou && !handled.contains($0.id) }) {
            let line = needy.step.isEmpty || needy.step == "Needs your OK" ? "It is waiting for your OK" : needy.step
            return Card(kind: .needs, agentId: needy.id, bird: kind(of: needy.id), title: "\(short(needy.title)) needs your OK",
                        lines: [(bird: nil, text: line)], button: "Go to its chat", until: nil)
        }
        if let away = awayCard { return away }
        if let done = doneCard {
            if let until = done.until, until > Date() { return done }
            doneCard = nil
        }
        return nil
    }

    private func pressed(_ card: Card) {
        switch card.kind {
        case .away:
            awayCard = nil
        case .needs:
            handled.insert(card.agentId)
            openChat(card.agentId)
        case .done:
            doneCard = nil
            openChat(card.agentId)
        }
        refreshBird()
    }

    /// Takes you to an agent's chat: brings Claude to the front, or opens the chat's page when Claude isn't running.
    /// Perch still only looks: this opens a window, it sends nothing to the agent.
    private func openChat(_ id: String) {
        let appName = seen[id]?.app ?? "Claude"
        if let running = NSWorkspace.shared.runningApplications.first(where: { $0.activationPolicy == .regular && ($0.localizedName ?? "") == appName }) {
            running.activate(options: [.activateAllWindows])
            return
        }
        var path = ""
        if let range = id.range(of: "session_") { path = "/code/" + String(id[range.lowerBound...]) }
        if let url = URL(string: "https://claude.ai" + path) { NSWorkspace.shared.open(url) }
    }

    // ---- What the bird does ----
    private func refreshBird() {
        let card = currentCard()
        guard let agent = focus else {
            overlay.view.show = BirdShow(kind: "chicken", mood: card?.kind == .needs ? .needsYou : .asleep, name: "", sign: "No chats yet", eggs: 0, helpers: 0, card: card)
            refreshFlock()
            statusItem.button?.title = ""
            return
        }
        let now = Date()
        // Agents seen on screen or reporting say when they started; the ones read from this Mac's files don't.
        let knowsStart = !agents.contains { $0.id == agent.id }
        if agent.id != focusId {
            focusId = agent.id
            lastState = agent.state
            lastEggs = agent.eggs
            lastStep = agent.step
            stepAt = now
            turnedAt = now
            busyFrom = knowsStart ? agent.lastActive : now
        }
        let wasBusy = lastState == .working || lastState == .thinking
        let isBusy = agent.state == .working || agent.state == .thinking
        if isBusy && !wasBusy { onItUntil = now.addingTimeInterval(2.5); busyFrom = knowsStart ? agent.lastActive : now }
        if agent.eggs > lastEggs { eggUntil = now.addingTimeInterval(4) }
        if agent.step != lastStep { lastStep = agent.step; stepAt = now }
        lastState = agent.state
        lastEggs = agent.eggs

        var show = BirdShow(kind: kind(of: agent.id), mood: .asleep, name: short(agent.title, 28), sign: "", eggs: agent.eggs, helpers: agent.helpers, card: card)
        switch agent.state {
        case .needsYou:
            show.mood = .needsYou
        case .working, .thinking:
            // The sign takes turns between the most telling things it knows: the task the chat is on, what its
            // helpers are doing, its latest step, and how long it has been. The bird keeps small habits meanwhile.
            let waited = now.timeIntervalSince(busyFrom)
            let minutes = Int(waited / 60)
            var says: [String] = []
            if !agent.task.isEmpty { says.append(agent.task) }
            if let job = agent.jobs.first { says.append(agent.jobs.count > 1 ? "Helpers: \(job) +\(agent.jobs.count - 1)" : "Helper: \(job)") }
            if !agent.step.isEmpty && agent.step != agent.task && !agent.step.hasPrefix("Sent a helper") { says.append(agent.step) }
            if minutes >= 1 { says.append("\(minutes) \(minutes == 1 ? "minute" : "minutes") so far") }
            if says.isEmpty { says.append(agent.state == .thinking ? "Thinking" : "Working") }
            let turn = Int(waited / 6)
            show.sign = short(says[turn % says.count], 30)
            let habits: [Mood] = agent.state == .working ? [.working, .working, .peck, .working, .hum] : [.thinking, .peck, .thinking, .stretch]
            show.mood = habits[Int(waited / 9) % habits.count]
        case .finished:
            show.mood = now.timeIntervalSince(agent.lastActive) < 30 ? .done : .waiting
            show.sign = agent.eggs > 0 ? "Done · \(agent.eggs) \(agent.eggs == 1 ? "egg" : "eggs") today" : "Done. Your turn"
        case .resting:
            show.mood = open.contains(where: { $0.key == agent.id }) ? .idle : .asleep
            show.sign = "Resting"
        }
        if now < onItUntil { show.mood = .onIt; show.sign = "On it!" }
        if now < eggUntil && isBusy { show.mood = .egg; show.sign = "Task done" }
        if card != nil { show.sign = ""; show.name = "" }
        // Other chats on the branch beside it: any that need you first, then the ones working.
        let others = live.filter { $0.id != agent.id }
        let needy = others.filter { $0.state == .needsYou }
        let busyOthers = others.filter { $0.state == .working || $0.state == .thinking }
        show.friends = (needy.map { (id: $0.id, kind: kind(of: $0.id), needs: true) } + busyOthers.map { (id: $0.id, kind: kind(of: $0.id), needs: false) }).prefix(3).map { $0 }
        if let card = card, card.kind == .needs { show.mood = .needsYou }
        overlay.view.show = show

        statusItem.button?.image = birdImage(kind: show.kind, height: 18)
        let needing = live.filter { $0.state == .needsYou }.count
        let busy = live.filter { $0.state == .working || $0.state == .thinking }.count
        statusItem.button?.title = needing > 0 ? " \(needing) need\(needing == 1 ? "s" : "") you" : (busy > 0 ? " \(busy)" : "")
        refreshFlock()
    }

    // ---- Updates ----
    /// Installs a newer Perch when there is one, at a quiet moment: no card on screen and the flock closed.
    private func checkForUpdate(then: ((String) -> Void)? = nil) {
        updater.check(ready: { [weak self] in
            guard let self = self else { return false }
            return self.currentCard() == nil && !self.flock.isShown
        }, done: { [weak self] words in then?(words); self?.pushCenter() })
    }

    @objc private func checkNow() {
        checkForUpdate { words in
            let alert = NSAlert()
            alert.messageText = words
            alert.runModal()
        }
    }

    // ---- The flock: what opens when you click the bird ----
    private func toggleFlock() {
        if flock.isShown { flock.hide(); return }
        refreshFlock()
        flock.show(beside: overlay.panel.frame)
    }

    /// Gives a chat the name you want it to have in Perch.
    private func rename(_ id: String) {
        guard let agent = live.first(where: { $0.id == id }) else { return }
        let alert = NSAlert()
        alert.messageText = "Name this chat"
        alert.informativeText = "This is the name Perch shows on the sign and in the flock."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = agent.title
        alert.accessoryView = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        var given = names
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        given[id] = name.isEmpty ? nil : String(name.prefix(40))
        names = given
        refreshBird()
        refreshFlock()
    }

    private func follow(_ id: String) {
        followId = id
        defaults.set(followId, forKey: "follow")
        refreshBird()
    }

    /// Every chat as a row: what needs you first, then what's working, then what's done, then the quiet ones.
    private func refreshFlock() {
        guard flock.isShown else { return }
        let now = Date()
        let onBranch = focus?.id
        let order: (AgentState) -> Int = { state in
            switch state { case .needsYou: return 0; case .working: return 1; case .thinking: return 1; case .finished: return 2; case .resting: return 3 }
        }
        let all = live.sorted { (order($0.state), -$0.lastActive.timeIntervalSince1970) < (order($1.state), -$1.lastActive.timeIntervalSince1970) }
        flock.view.rows = all.compactMap { agent -> FlockRow? in
            let age = now.timeIntervalSince(agent.lastActive)
            let section: String
            switch agent.state {
            case .needsYou: section = "Needs you"
            case .working, .thinking: section = "Working now"
            default: section = age < 12 * 3600 ? "Used today" : (age < 7 * 86_400 ? "Earlier this week" : "")
            }
            if section.isEmpty { return nil }
            let minutes = Int(now.timeIntervalSince(agent.lastActive) / 60)
            let mood: Mood
            let line: String
            switch agent.state {
            case .needsYou:
                mood = .needsYou; line = agent.task.isEmpty ? "Needs your OK" : "Needs your OK · \(agent.task)"
            case .working:
                mood = .working
                line = (!agent.task.isEmpty ? agent.task : (agent.step.isEmpty ? "Working" : agent.step)) + (minutes >= 1 ? " · \(minutes) min" : "")
            case .thinking:
                mood = .thinking; line = minutes >= 1 ? "Thinking · \(minutes) min" : "Thinking"
            case .finished:
                mood = .done; line = "Done \(ago(agent.lastActive)). Your turn"
            case .resting:
                mood = .asleep; line = agent.step.isEmpty ? "Resting" : "Resting · last: \(agent.step)"
            }
            return FlockRow(id: agent.id, section: section, kind: kind(of: agent.id), mood: mood, name: agent.title, line: line, jobs: agent.jobs, eggs: agent.eggs, helpers: agent.helpers,
                            needsYou: agent.state == .needsYou, working: agent.state == .working || agent.state == .thinking, onBranch: agent.id == onBranch)
        }
        let working = all.filter { $0.state == .working || $0.state == .thinking }.count
        let needing = all.filter { $0.state == .needsYou }.count
        var header = all.count == 1 ? "1 chat" : "\(all.count) chats"
        if working > 0 { header += " · \(working) working" }
        if needing > 0 { header += " · \(needing) need\(needing == 1 ? "s" : "") you" }
        flock.view.header = header
        flock.view.accessNote = accessReason()
        flock.fit(beside: overlay.panel.frame)
    }

    // ---- The Mac permission that lets Perch see which chat is open ----
    /// Where Perch is running from. macOS runs an app opened from Downloads from a hidden copy, and a permission
    /// switched on for it never sticks, so Perch has to live in Applications.
    private var runsFromApplications: Bool {
        let path = Bundle.main.bundlePath
        return path.hasPrefix("/Applications/") && !path.contains("/AppTranslocation/")
    }

    /// Why Perch can't see which chat is open, in plain words, or "" when it can.
    private func accessReason() -> String {
        if !watchScreen || watcher.isAllowed { return "" }
        if !runsFromApplications { return "Perch is running from Downloads, so your Mac ignores its permission. Fix it moves Perch to Applications." }
        return "Perch can't see which chat is open yet. Fix it clears the old permission and asks again."
    }

    /// The one fix: move to Applications if needed, clear the stale permission, and ask again.
    private func fixAccess() {
        let reset = { () -> Void in
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
            task.arguments = ["reset", "Accessibility", Bundle.main.bundleIdentifier ?? "app.perch.mac"]
            try? task.run()
            task.waitUntilExit()
        }
        if !runsFromApplications {
            let target = URL(fileURLWithPath: "/Applications/Perch.app")
            let fm = FileManager.default
            if fm.fileExists(atPath: target.path) { try? fm.trashItem(at: target, resultingItemURL: nil) }
            do {
                try fm.copyItem(at: Bundle.main.bundleURL, to: target)
            } catch {
                let alert = NSAlert()
                alert.messageText = "Perch couldn't move itself"
                alert.informativeText = "Drag Perch into your Applications folder, then open it from there."
                alert.runModal()
                return
            }
            let strip = Process()
            strip.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
            strip.arguments = ["-dr", "com.apple.quarantine", target.path]
            try? strip.run()
            strip.waitUntilExit()
            reset()
            // Open the copy in Applications, then close this one.
            let relaunch = Process()
            relaunch.executableURL = URL(fileURLWithPath: "/bin/sh")
            relaunch.arguments = ["-c", "sleep 1; open \"\(target.path)\""]
            try? relaunch.run()
            NSApp.terminate(nil)
            return
        }
        reset()
        watcher.ask()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") { NSWorkspace.shared.open(url) }
    }

    // ---- The control center ----
    private func row(for agent: Agent, where place: String, at date: Date, extra: [String: Any] = [:]) -> [String: Any] {
        let mood: String
        switch agent.state {
        case .needsYou: mood = "needs"
        case .working: mood = "working"
        case .thinking: mood = "thinking"
        case .finished: mood = "done"
        case .resting: mood = "asleep"
        }
        let helper: [String: Any] = ["job": "A helper", "type": "helper", "plain": "Working", "detail": "", "working": true, "steps": 0]
        var row: [String: Any] = [
            "id": agent.id, "title": agent.title, "kind": kind(of: agent.id), "mood": mood,
            "updated_at": stamps.string(from: date), "where": place, "open": open.contains { $0.key == agent.id },
            "detail": ["steps": agent.step.isEmpty ? [] : [["at": stamps.string(from: date), "plain": agent.step, "detail": ""]],
                       "helpers": Array(repeating: helper, count: min(agent.helpers, 6)), "eggs": agent.eggs],
        ]
        switch agent.state {
        case .needsYou: row["post_turn_summary"] = ["needs_action": "It needs your OK"]
        case .working, .thinking: row["task_summary"] = agent.step.isEmpty ? "Working" : agent.step
        case .finished: row["post_turn_summary"] = ["recent_action": "Finished. Your turn"]
        case .resting: row["post_turn_summary"] = ["recent_action": agent.step.isEmpty ? "Quiet" : "Last step: \(agent.step)"]
        }
        for (key, value) in extra { row[key] = value }
        return row
    }

    private func pushCenter() {
        guard center.window.isVisible else { return }
        var rows: [[String: Any]] = []
        var covered = Set<String>()
        var names = Set<String>()
        for report in remote {
            let agent = self.agent(for: report)
            covered.insert(agent.id)
            names.insert(agent.title.lowercased())
            rows.append(row(for: agent, where: report.isCloud ? "Claude Code, in the cloud" : "Claude Code, on a computer", at: report.at))
        }
        for chat in open where !covered.contains(chat.key) {
            let agent = self.agent(for: chat)
            covered.insert(agent.id)
            names.insert(agent.title.lowercased())
            rows.append(row(for: agent, where: chat.app, at: Date(), extra: ["seen": true]))
        }
        for agent in agents where !names.contains(agent.title.lowercased()) {
            names.insert(agent.title.lowercased())
            rows.append(row(for: agent, where: "Claude Code on this Mac", at: agent.lastActive))
        }
        for (id, chat) in seen.sorted(by: { $0.value.lastSeen > $1.value.lastSeen }) where watchScreen && !covered.contains(id) && !names.contains(chat.title.lowercased()) {
            rows.append([
                "id": id, "title": chat.title, "kind": kind(of: id), "mood": "asleep",
                "updated_at": stamps.string(from: chat.lastSeen), "where": chat.app, "seen": true, "open": false,
                "detail": ["steps": [], "helpers": [], "eggs": 0],
                "post_turn_summary": ["recent_action": "Not on screen right now"],
            ])
        }
        center.push(["agents": rows, "info": [
            "access": watcher.isAllowed || !watchScreen, "watchScreen": watchScreen, "accessWhy": accessReason(), "place": overlay.place.rawValue, "front": seen[frontKey]?.title ?? "",
            "report": String(seenReport().prefix(3000)), "reports": reports.status, "hasKey": !reports.key.isEmpty,
            "size": defaults.string(forKey: "size") == "small" ? "small" : "normal",
        ]])
    }

    /// What Perch read from the AI app in front, as text, for checking by eye.
    private func seenReport() -> String {
        guard let chat = open.first(where: { $0.key == frontKey }) ?? open.first else { return "Perch sees no chat in an AI app right now. Open a chat in Claude or ChatGPT." }
        var lines = [
            "App: \(chat.app) (\(chat.bundleId))",
            "Chat name Perch chose: \(chat.title.isEmpty ? "none" : chat.title)",
            "Looks busy: \(chat.looksBusy ? "yes" : "no")  Stop button: \(chat.hasStop ? "yes" : "no")  Words changing: \(chat.isChanging ? "yes" : "no")",
            "Letters in the box you type in: \(chat.typed)  Each look takes: \(chat.tookMs) ms",
            "Window name: \(chat.windowTitle)",
            "Page name: \(chat.pageTitle)",
            "Page address: \(chat.pagePath)",
            "Other chats found in the side list: \(chat.listed.count)",
            "Bottom of the window (\(chat.bottom.count)):",
        ]
        lines.append(contentsOf: chat.bottom.prefix(16).map { "- " + String($0.prefix(60)) })
        return lines.joined(separator: "\n")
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
            setPlace((message["place"] as? String) == "hidden" ? .hidden : .pinned)
        case "size":
            let size = (message["size"] as? String) == "small" ? "small" : "normal"
            defaults.set(size, forKey: "size")
            overlay.setUnit(size == "small" ? 2 : 3)
            pushCenter()
        case "access":
            watcher.ask()
        case "watchScreen":
            let on = message["on"] as? Bool ?? false
            defaults.set(on, forKey: "watchScreen")
            if !on { open = []; frontKey = "" } else if !watcher.isAllowed { fixAccess() }
            afterNews()
        case "fixAccess":
            fixAccess()
        case "key":
            reports.saveKey(message["key"] as? String ?? "")
            fetchReports()
            pushCenter()
        case "pasteKey":
            // The key you copied, saved straight from the clipboard (no typing, no Cmd+V).
            let copied = (NSPasteboard.general.string(forType: .string) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !copied.isEmpty, copied.count <= 200, !copied.contains(" ") else { NSSound.beep(); return }
            reports.saveKey(copied)
            fetchReports()
            pushCenter()
        case "forget":
            if let id = message["id"] as? String { forget(id); refreshBird(); pushCenter() }
        case "copySeen":
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(seenReport(), forType: .string)
        default:
            break
        }
    }

    // ---- Clicking the bird: choose which agent it shows, or open the control center ----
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
        menu.popUp(positioning: nil, at: NSPoint(x: 16, y: BirdView.birdHeight + 14), in: overlay.view)
    }

    @objc private func pickFollow(_ sender: NSMenuItem) {
        follow(sender.representedObject as? String ?? "")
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
    private func placeItems() -> [NSMenuItem] {
        [(Place.pinned, "Show the bird"), (Place.hidden, "Hide the bird")].map { (pair: (Place, String)) -> NSMenuItem in
            let (place, title) = pair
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
        for item in placeItems() { menu.addItem(item) }
        menu.addItem(.separator())
        let update = NSMenuItem(title: "Check for updates", action: #selector(checkNow), keyEquivalent: "")
        update.target = self
        menu.addItem(update)
        let version = NSMenuItem(title: "Perch 1.1 (build \(updater.build)) · \(updater.status)", action: nil, keyEquivalent: "")
        version.isEnabled = false
        menu.addItem(version)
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

    /// The menu at the top of the screen while Perch is in front, so Cmd+Q works like any app.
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
        // Without an Edit menu a Mac app can't paste (Cmd+V just beeps), so the key box needs this one.
        let editItem = NSMenuItem()
        main.addItem(editItem)
        let edit = NSMenu(title: "Edit")
        edit.addItem(NSMenuItem(title: "Undo", action: Selector(("undo:")), keyEquivalent: "z"))
        let redo = NSMenuItem(title: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(redo)
        edit.addItem(.separator())
        edit.addItem(NSMenuItem(title: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        edit.addItem(NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        edit.addItem(NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        edit.addItem(NSMenuItem(title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        editItem.submenu = edit
        NSApp.mainMenu = main
    }

    @objc private func quit() { NSApp.terminate(nil) }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
