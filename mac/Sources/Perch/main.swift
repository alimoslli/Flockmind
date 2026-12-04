import AppKit
import Carbon

// Perch for Mac. Your AI agents as birds, living on the edge of your screen.
// Read only: it looks, and never sends anything to an agent.
//
// What it shows:
//   - a home on the screen's edge (you pick which), with a perch where chats that are working sit, each with a small
//     bubble saying what it is doing; finished tasks are eggs that fly into the home;
//   - the bird of the chat you're in, which comes down to you while you wait;
//   - a bird that needs you, which flies to the middle of the screen until you tap it.

/// A chat Perch has seen in an AI app. It is remembered, so it stays in the Perch window.
struct SeenChat {
    var title: String
    var app: String
    var lastSeen: Date
}

/// A task a chat finished today, for the Perch window.
struct DoneItem: Codable {
    var id: String
    var name: String
    var kind: String
    var text: String
    var at: Date
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let reader = AgentReader()
    private let stage = Stage()
    private let center = ControlCenter()
    private let watcher = FrontWatcher()
    private let reports = ReportReader()
    private let updater = Updater()
    private var murmurKey: GlobalHotKey?
    private let choir = Choir()
    /// On unless you turned them off.
    private var soundsOn: Bool { defaults.object(forKey: "sounds") == nil ? true : defaults.bool(forKey: "sounds") }
    private var autoDance: Bool { defaults.object(forKey: "autoDance") == nil ? true : defaults.bool(forKey: "autoDance") }
    private let watchQueue = DispatchQueue(label: "perch.watch", qos: .utility)
    private let defaults = UserDefaults.standard
    private let stamps = ISO8601DateFormatter()
    private var statusItem: NSStatusItem!
    private var timers: [Timer] = []
    private var isWatching = false
    private var isReading = false
    private var isFetching = false
    private var connectCache: [[String: Any]] = []
    private var connectAt = Date.distantPast
    private var localNewest = Date.distantPast
    private var localCount = -1
    /// Your Claude Code plug-in is older than the one this build expects (PluginCheck.swift).
    private var pluginBehind = false

    // What Perch knows, from three places.
    /// Claude Code on this Mac, read from its own files.
    private var agents: [Agent] = []
    /// Every report Perch has received, kept on this Mac, newest per chat. The Perch service only remembers chats
    /// that are busy right now, so Perch keeps its own memory: a chat that finished an hour ago is still known.
    private var remote: [Report] = []
    /// The chat on screen in each AI app that is running.
    private var open: [FrontChat] = []
    private var seen: [String: SeenChat] = [:]
    private var forgotten = Set<String>()

    /// The chat in the AI app you last had in front.
    private var frontKey = ""
    /// The agent you chose to follow, or "" for "the chat I have open".
    private var followId = ""
    private var busyBefore: [String: Bool] = [:]
    private var busySince: [String: Date] = [:]
    private var doneAt: [String: Date] = [:]

    // What each chat was last seen doing, to notice a change (a new egg, a start).
    private var lastEggs: [String: Int] = [:]
    private var lastStates: [String: AgentState] = [:]
    private var startedAt: [String: Date] = [:]
    /// When each bird sat down on the perch, so it keeps its spot.
    private var onPerchSince: [String: Date] = [:]
    /// What each chat was last working on, so a finished task can be named.
    private var lastTask: [String: String] = [:]
    /// A "needs you" you have already looked at (you opened its chat or tapped its bird), by report and its time.
    /// It stays quiet until that chat reports something new.
    private var seenNeeds: [String: Date] = [:]
    private var frontSince: (id: String, at: Date) = ("", .distantPast)
    /// Tasks finished today, newest last.
    private var doneLog: [DoneItem] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Installed as Perch.app by an older copy's update: become Flockmind.app and reopen from there.
        if Rename.moveIfNeeded() { NSApp.terminate(nil); return }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = birdImage(kind: "chicken", height: 18)
        statusItem.button?.imagePosition = .imageLeft
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        loadSeen()
        loadReports()
        loadDone()
        followId = defaults.string(forKey: "follow") ?? ""
        // The stage: your home, its perch, and how the birds behave, as you left them.
        stage.home.theme = homeTheme(defaults.string(forKey: "home") ?? "honey")
        if defaults.object(forKey: "perchLength") != nil { stage.home.perchLength = CGFloat(defaults.double(forKey: "perchLength")) }
        stage.mode = BirdMode(rawValue: defaults.string(forKey: "mode") ?? "") ?? .box
        if defaults.object(forKey: "dropX") != nil { stage.dropPoint = CGPoint(x: defaults.double(forKey: "dropX"), y: defaults.double(forKey: "dropY")) }
        // The home grew taller for its signboard: move a saved spot down once so the perch stays where you left it.
        if defaults.object(forKey: "homeY") != nil && !defaults.bool(forKey: "signboardHome") {
            defaults.set(defaults.double(forKey: "homeY") - 98, forKey: "homeY")
        }
        defaults.set(true, forKey: "signboardHome")
        if defaults.object(forKey: "homeY") != nil { stage.edgeY = CGFloat(defaults.double(forKey: "homeY")) }
        stage.unit = defaults.string(forKey: "size") == "small" ? 2 : 3
        stage.hidden = defaults.string(forKey: "place") == "hidden"
        stage.onHouse = { [weak self] in self?.openCenter() }
        stage.onOpen = { [weak self] id in self?.openChat(id) }
        stage.onDropped = { [weak self] point in
            self?.defaults.set(Double(point.x), forKey: "dropX")
            self?.defaults.set(Double(point.y), forKey: "dropY")
            self?.defaults.set(BirdMode.drop.rawValue, forKey: "mode")
            self?.pushCenter()
        }
        stage.onEdgeMoved = { [weak self] y in self?.defaults.set(Double(y), forKey: "homeY") }
        stage.side = Side(rawValue: defaults.string(forKey: "side") ?? "") ?? .right
        stage.onSide = { [weak self] side in self?.defaults.set(side.rawValue, forKey: "side") }
        // Murmuration: Option+X anywhere. Its flock is the agents in your list (what the Flockmind window shows).
        stage.flockAgents = { [weak self] in
            guard let self = self else { return [] }
            let now = Date()
            return self.live.filter { $0.state != .resting || now.timeIntervalSince($0.lastActive) < 7 * 86_400 }.map { (id: $0.id, kind: self.kind(of: $0.id)) }
        }
        choir.on = soundsOn
        stage.onChirp = { [weak self] kind in self?.choir.chirp(kind) }
        stage.toss.best = defaults.integer(forKey: "bestToss")
        stage.onTossStreak = { [weak self] streak in
            guard let self = self else { return }
            if streak > self.defaults.integer(forKey: "bestToss") { self.defaults.set(streak, forKey: "bestToss"); self.pushCenter() }
        }
        stage.onStacked = { [weak self] height in
            guard let self = self else { return }
            if height > self.defaults.integer(forKey: "bestStack") { self.defaults.set(height, forKey: "bestStack"); self.pushCenter() }
        }
        murmurKey = GlobalHotKey(keyCode: UInt32(kVK_ANSI_X), modifiers: UInt32(optionKey)) { [weak self] in self?.stage.toggleMurmuration() }
        stage.nestItems = { [weak self] in
            guard let self = self else { return [] }
            return self.doneLog.reversed().map { (kind: $0.kind, text: $0.text, chat: $0.name, at: $0.at) }
        }
        stage.onLength = { [weak self] length in self?.defaults.set(Double(length), forKey: "perchLength"); self?.refreshBird() }
        stage.apply()
        center.onMessage = { [weak self] message in self?.handle(message) }
        buildMainMenu()
        NSApp.applicationIconImage = appIcon()
        // The Perch window opens by itself only the first time; after that the house is the way in.
        if !defaults.bool(forKey: "welcomed") { defaults.set(true, forKey: "welcomed"); openCenter() }

        // About thirty frames a second for the birds and eggs; what they show is worked out twice a second.
        var frames = 0
        timers.append(Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.stage.step()
            frames += 1
            if frames % 15 == 0 { self.refreshBird() }
        })
        timers.append(Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.readAgents() })
        timers.append(Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.watchFront() })
        // Switching apps changes the bird at once, not on the next look.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            self?.watchFront()
        }
        timers.append(Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in self?.fetchReports() })
        // Perch keeps itself up to date: soon after it opens, then every three hours.
        timers.append(Timer.scheduledTimer(withTimeInterval: 3 * 3600, repeats: true) { [weak self] _ in self?.checkForUpdate() })
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in self?.checkForUpdate() }
        for timer in timers { RunLoop.main.add(timer, forMode: .common) }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.stage.apply() }
        readAgents()
        fetchReports()
        // Asked once: following the chat you're on needs the Mac's permission.
        if watchScreen && !watcher.isAllowed && !defaults.bool(forKey: "askedAccess") && defaults.bool(forKey: "welcomeDone") {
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
            // Agents on this Mac that report through their own hooks (Codex, Cursor, …).
            let local = LocalReports.read()
            let behind = PluginCheck.behind(local.map { (app: $0.app, plugin: $0.plugin, at: $0.at) }, expected: PluginCheck.expected, installed: Connectors.claudePlugin)
            DispatchQueue.main.async {
                self.isReading = false
                self.agents = found
                self.notePlugin(behind)
                let newest = local.map { $0.at }.max() ?? .distantPast
                if newest > self.localNewest || local.count != self.localCount {
                    self.localNewest = newest
                    self.localCount = local.count
                    self.mergeReports(local)
                }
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
            // Names read by mistake from a page's hidden "Skip to content" link are dropped.
            if title.lowercased().hasPrefix("skip to") { continue }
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
        linkedKey(report.id, title: report.title) ?? "report:\(report.id)"
    }

    /// The key of the chat Perch saw on screen for this chat: by its address (it ends in the chat's id) or, when the
    /// app doesn't show the address, by its name, when exactly one chat open on screen has that name.
    private func linkedKey(_ id: String, title: String) -> String? {
        if let byAddress = seen.keys.first(where: { $0.hasSuffix(id) }) { return byAddress }
        let name = (title.isEmpty ? reports.roster.first { $0.id == id }?.title ?? "" : title).lowercased()
        guard name.count >= 3 else { return nil }
        let byName = open.filter { $0.title.lowercased() == name }.map { $0.key }
        return byName.count == 1 ? byName[0] : nil
    }

    /// An agent as its own report describes it. Working goes stale after twenty minutes of silence.
    private func agent(for report: Report) -> Agent {
        let id = reportId(report)
        let listed = reports.roster.first { $0.id == report.id }?.title ?? ""
        let title = seen[id]?.title ?? (!listed.isEmpty ? listed : (!report.title.isEmpty ? report.title : (report.project.isEmpty ? "A \(report.app ?? "Claude Code") chat" : "\(report.app.map { $0 == "Claude Code" ? "" : $0 + " · " } ?? "")\(report.project)")))
        let quiet = Date().timeIntervalSince(report.at)
        let state: AgentState
        // Working: a step in the last minute and a half. Thinking: still on its turn but quiet (writing or thinking).
        // A turn silent for fifteen minutes has stopped somewhere: idle. Done: its turn ended, your turn, for half an
        // hour; then idle. Needs you: until it is answered (or an hour).
        switch report.state {
        case "needs" where seenNeeds[report.id] == report.at: state = .finished
        case "needs": state = quiet < 3600 ? .needsYou : .resting
        // A turn that hasn't ended is still going, even when it's quiet (one long command, or waiting on its
        // helpers): thinking, for up to three hours; only then is it treated as stopped.
        case "working": state = quiet < 90 ? .working : (quiet < 3 * 3600 || report.helpers > 0 ? .thinking : .resting)
        // Out of juice until the limit lifts (when it said when), or for at most six hours.
        case "limit": state = quiet < 6 * 3600 && !limitLifted(report.resets ?? "") ? .limited : .resting
        default: state = quiet < 1800 ? .finished : .resting
        }
        return Agent(id: id, title: title, project: report.project, state: state, step: report.line,
                     lastActive: state == .working || state == .thinking ? report.since : report.at, eggs: report.eggs, helpers: report.helpers,
                     task: state == .working || state == .thinking || state == .needsYou ? report.task : "",
                     jobs: state == .working || state == .thinking ? report.jobs : [], finished: report.finished ?? [], summary: report.summary ?? "",
                     resets: state == .limited ? resetsWords(report.resets ?? "") : "",
                     answered: report.state == "needs" && state == .finished)
    }

    private func isoMoment(_ text: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: text) ?? ISO8601DateFormatter().date(from: text)
    }

    /// A reset given as a moment has passed.
    private func limitLifted(_ resets: String) -> Bool {
        guard let at = isoMoment(resets) else { return false }
        return at < Date()
    }

    /// When the limit lifts, in plain words: "5:00 PM" for a moment, or Claude Code's own words ("5pm").
    private func resetsWords(_ resets: String) -> String {
        if let at = isoMoment(resets) {
            let f = DateFormatter(); f.dateStyle = Calendar.current.isDateInToday(at) ? .none : .short; f.timeStyle = .short
            return f.string(from: at)
        }
        return resets.replacingOccurrences(of: #"\s*\(.*\)"#, with: "", options: .regularExpression)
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
        let busyOnScreen = Dictionary(open.filter { $0.looksBusy }.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        let reported = remote.map { report -> Agent in
            var agent = self.agent(for: report)
            if busyOnScreen[agent.id] != nil, ![.working, .thinking, .needsYou, .limited].contains(agent.state) {
                agent.state = .thinking
                agent.lastActive = busySince[agent.id] ?? Date()
            }
            return agent
        }
        var ids = Set(reported.map { $0.id })
        let chats = open.map { agent(for: $0) }.filter { ids.insert($0.id).inserted }
        // Every other chat Claude lists, even ones that never reported and you haven't opened.
        let reportedIds = Set(remote.map { $0.id })
        let listed = reports.roster.filter { !reportedIds.contains($0.id) }.map { agent(for: $0) }.filter { ids.insert($0.id).inserted }
        let names = Set((reported + chats + listed).map { $0.title.lowercased() })
        return reported + chats + listed + agents.filter { !names.contains($0.title.lowercased()) }
    }

    /// A chat from Claude's own list. The list only says which chats exist and when each was last used: it is never
    /// trusted to say a chat needs you (its "waiting" tag can be a day old), so only a chat's own live report can call a
    /// bird over. It counts as working only while it was busy in the last ten minutes.
    private func agent(for chat: RosterChat) -> Agent {
        let id = linkedKey(chat.id, title: chat.title) ?? "report:\(chat.id)"
        let quiet = Date().timeIntervalSince(chat.updatedAt)
        let state: AgentState
        if chat.status == "working" && quiet < 600 && Date().timeIntervalSince(reports.rosterAt) < 600 { state = .working }
        else { state = quiet < 1800 ? .finished : .resting }
        return Agent(id: id, title: seen[id]?.title ?? (chat.title.isEmpty ? "A chat" : chat.title), project: "", state: state,
                     step: "", lastActive: chat.updatedAt, eggs: 0, helpers: 0)
    }

    /// The agent the bird stands for: the one you chose, else the chat you have open, else whichever is busiest.
    private var focus: Agent? {
        let all = live
        if !followId.isEmpty, let chosen = all.first(where: { $0.id == followId }) { return chosen }
        if watchScreen, let inFront = all.first(where: { $0.id == frontKey }) { return inFront }
        let rank: (AgentState) -> Int = { state in
            switch state { case .needsYou: return 0; case .limited: return 1; case .working: return 2; case .thinking: return 3; case .finished: return 4; case .resting: return 5 }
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

    // ---- Noticing changes: a chat that starts, and a task that finishes (an egg) ----
    private func noticeChanges() {
        let now = Date()
        for agent in live {
            let wasBusy = lastStates[agent.id].map { $0 == .working || $0 == .thinking } ?? true
            let isBusy = agent.state == .working || agent.state == .thinking
            if isBusy && !wasBusy { startedAt[agent.id] = now }
            // A big task done (a turn that ran fifteen minutes or more): the flock dances, at most every ten minutes.
            if autoDance, wasBusy && agent.state == .finished, let began = startedAt[agent.id], now.timeIntervalSince(began) >= 15 * 60,
               now.timeIntervalSince(lastDance) > 600 {
                lastDance = now
                danceNow()
            }
            lastStates[agent.id] = agent.state
            if !agent.task.isEmpty { lastTask[agent.id] = agent.task }
            let before = lastEggs[agent.id]
            lastEggs[agent.id] = agent.eggs
            // A new egg: it flies into the home, and the finished task joins today's list.
            if let before = before, agent.eggs > before {
                // What got done, by name (from the chat's own report), said in plain words.
                let count = min(agent.eggs - before, 5)
                let named = Array(agent.finished.prefix(count))
                for i in 0..<count {
                    // Oldest first, so the newest lands last; a name the report didn't carry falls back to the task it was on.
                    let index = count - 1 - i
                    let what = Self.plainDone(index < named.count ? named[index] : (lastTask[agent.id] ?? ""))
                    doneLog.append(DoneItem(id: agent.id, name: agent.title, kind: kind(of: agent.id), text: what, at: now))
                    stage.layEgg(from: agent.id, kind: kind(of: agent.id))
                }
                defaults.set(defaults.integer(forKey: "eggsEver") + agent.eggs - before, forKey: "eggsEver")
                saveDone()
            }
        }
    }

    /// A finished task in plain words. A helper's job reads "A helper researched …".
    static func plainDone(_ raw: String) -> String {
        if raw.hasPrefix("helper:") {
            let said = Plain.done(String(raw.dropFirst(7)))
            return said.isEmpty ? "A helper finished its job" : "A helper " + said.prefix(1).lowercased() + said.dropFirst()
        }
        let said = Plain.done(raw)
        return said.isEmpty || raw == "Finished a task" || raw == "A helper finished" ? "Finished a task" : said
    }

    private func loadDone() {
        guard let data = defaults.data(forKey: "doneLog"), let stored = try? JSONDecoder().decode([DoneItem].self, from: data) else { return }
        doneLog = stored.filter { Calendar.current.isDateInToday($0.at) }
    }

    private func saveDone() {
        doneLog = doneLog.filter { Calendar.current.isDateInToday($0.at) }.suffix(200).map { $0 }
        if let data = try? JSONEncoder().encode(doneLog) { defaults.set(data, forKey: "doneLog") }
    }

    /// The rare bird hatches from your 100th finished task.
    private var phoenixUnlocked: Bool { defaults.integer(forKey: "eggsEver") >= 100 }

    /// Takes you to an agent's chat: brings Claude to the front, or opens the chat's page when Claude isn't running.
    /// Perch still only looks: this opens a window, it sends nothing to the agent.
    private func openChat(_ id: String) {
        markSeen(id)
        // An agent on this Mac (Codex, Cursor, …): bring its own app or terminal forward.
        if seen[id] == nil, let report = remote.first(where: { "report:\($0.id)" == id }), !report.isCloud {
            // The Codex app lives inside the ChatGPT app on some Macs.
            let names = ([report.host, report.app].compactMap { $0 } + (report.app == "Codex" ? ["ChatGPT"] : [])).filter { !$0.isEmpty && $0 != "Claude Code" }
            for name in names {
                if let running = NSWorkspace.shared.runningApplications.first(where: { $0.activationPolicy == .regular && ($0.localizedName ?? "") == name }) {
                    running.activate(options: [.activateAllWindows])
                    return
                }
            }
        }
        let appName = seen[id]?.app ?? "Claude"
        if let running = NSWorkspace.shared.runningApplications.first(where: { $0.activationPolicy == .regular && ($0.localizedName ?? "") == appName }) {
            running.activate(options: [.activateAllWindows])
            return
        }
        var path = ""
        if let range = id.range(of: "session_") { path = "/code/" + String(id[range.lowerBound...]) }
        if let url = URL(string: "https://claude.ai" + path) { NSWorkspace.shared.open(url) }
    }

    /// You looked at this chat: its "needs you" is answered as far as the birds go.
    private func markSeen(_ id: String) {
        if let report = remote.first(where: { reportId($0) == id }), report.state == "needs" { seenNeeds[report.id] = report.at }
    }

    // ---- What's on the screen ----
    /// The chat you're in: the one open in the AI app in front, when Perch can see it.
    private var youAgent: Agent? {
        guard watchScreen, open.contains(where: { $0.isFront && $0.key == frontKey }) else { return nil }
        return live.first { $0.id == frontKey }
    }

    private func stageBird(_ agent: Agent) -> StageBird {
        let now = Date()
        let minutes = Int(now.timeIntervalSince(agent.lastActive) / 60)
        var mood: Mood
        var line: String
        switch agent.state {
        case .needsYou:
            mood = .needsYou
            // What it is waiting on, in its own words: a question, a plan to approve, or a permission.
            line = agent.step.isEmpty || agent.step == "Needs your OK" ? "needs your OK" : agent.step.prefix(1).lowercased() + agent.step.dropFirst()
        case .working:
            let habits: [Mood] = [.working, .working, .peck, .working, .hum]
            mood = habits[Int(now.timeIntervalSinceReferenceDate / 2.6) % habits.count]
            let doing = !agent.task.isEmpty ? Plain.say(agent.task, max: 44) : (agent.step.isEmpty ? "Working" : Plain.say(agent.step, max: 44))
            line = minutes >= 1 ? "\(doing) · \(minutes) min" : doing
        case .thinking:
            // Quiet for a while in the middle of a turn: before its first step it's thinking; after a step it may be
            // running one long step or thinking it over, so it is simply still working (never a guess at which).
            mood = .thinking
            let started = agent.step.isEmpty || agent.step == "On it" || agent.step == "Back at it"
            let what = !agent.task.isEmpty ? Plain.say(agent.task, max: 40) : (started ? "Thinking" : "Still working")
            line = minutes >= 1 ? "\(what) · \(minutes) min" : what
        case .finished:
            mood = now.timeIntervalSince(agent.lastActive) < 20 && !agent.answered ? .done : .waiting
            // Ready to judge: what the chat says happened, in its own one plain line.
            line = agent.summary.isEmpty ? "Your turn" : agent.summary
        case .resting:
            mood = .asleep; line = "Napping"
        case .limited:
            mood = .knockedOut
            line = agent.resets.isEmpty ? "Out of juice" : "Out of juice · back \(agent.resets)"
        }
        if let started = startedAt[agent.id], now.timeIntervalSince(started) < 2.5, agent.state == .working || agent.state == .thinking { mood = .onIt; line = "On it!" }
        let name = agent.title.hasPrefix("LF ") ? String(agent.title.dropFirst(3)) : agent.title
        return StageBird(id: agent.id, kind: kind(of: agent.id), mood: mood, name: short(name, 18), line: line, helpers: agent.helpers,
                         needs: agent.state == .needsYou,
                         ask: agent.state == .finished ? agent.summary
                            : agent.state != .needsYou ? "" : [agent.step.isEmpty ? "" : agent.step + ".", agent.task.isEmpty ? "" : "It was working on: \(agent.task)."].filter { !$0.isEmpty }.joined(separator: " "))
    }

    private func refreshBird() {
        let now = Date()
        // Having a chat that needs you open in front for a few seconds counts as looking at it.
        if let front = youAgent?.id {
            if frontSince.id != front { frontSince = (front, now) } else if now.timeIntervalSince(frontSince.at) > 4 { markSeen(front) }
        } else { frontSince = ("", now) }
        let all = live
        let you = youAgent
        let needy = all.filter { $0.state == .needsYou }
        let deck = all.filter { agent in
            guard agent.id != you?.id, agent.state != .needsYou else { return false }
            return agent.state == .working || agent.state == .thinking || agent.state == .limited || (agent.state == .finished && !agent.answered && now.timeIntervalSince(agent.lastActive) < 20)
        }
        // Each bird keeps its spot: the order they came onto the perch. A newcomer joins at the end, so nobody shuffles.
        for agent in deck where onPerchSince[agent.id] == nil { onPerchSince[agent.id] = now }
        let onPerch = Set(deck.map { $0.id })
        onPerchSince = onPerchSince.filter { onPerch.contains($0.key) }
        let since: (Agent) -> Date = { self.onPerchSince[$0.id] ?? now }
        // When more are working than fit, who gets a seat goes by what matters most now: one that just finished and has
        // its outcome to tell you, then the ones working, then any out of juice. The rest are "+N".
        let seat: (Agent) -> Int = { $0.state == .finished ? 0 : $0.state == .limited ? 2 : 1 }
        // The bird of the chat you're in sits first on the perch (when it stays home or takes laps), and takes half again the room.
        let youSits = you.map { $0.state != .needsYou } == true && (stage.mode == .home || stage.mode == .fly)
        let slots = (stage.home.perchLength - 14) / 50 - (youSits ? 1.5 : 0)
        let fits = max(youSits ? 0 : 1, Int(slots))
        let seated = Set(deck.sorted { (seat($0), since($0), $0.id) < (seat($1), since($1), $1.id) }.prefix(fits).map { $0.id })
        let resting = deck.filter { seated.contains($0.id) }.sorted { (since($0), $0.id) < (since($1), $1.id) } + deck.filter { !seated.contains($0.id) }
        stage.chatWindow = open.first(where: { $0.isFront && $0.key == frontKey })?.windowFrame
        let working = all.contains { $0.state == .working || $0.state == .thinking }
        // The perch: working agents first, with their helpers. Sleeping agents only fill the room that's left, up to
        // about three quarters of the perch (never fewer than four birds when there are that many), so it never
        // looks empty and working birds always have room for their helper chicks.
        var sitting = resting.prefix(fits).map(stageBird)
        let target = min(fits, max(4, Int((Double(fits) * 0.75).rounded(.up))))
        let helperRoom = resting.prefix(fits).filter { $0.helpers > 0 }.count
        let room = target - sitting.count - helperRoom
        if room > 0 {
            let taken = Set(resting.map { $0.id } + [you?.id ?? ""])
            let dozers = all.filter { !taken.contains($0.id) && $0.state != .needsYou && now.timeIntervalSince($0.lastActive) < 7 * 86_400 }
                .sorted { $0.lastActive > $1.lastActive }
                .prefix(room)
                .map { agent -> StageBird in var bird = stageBird(agent); bird.mood = .asleep; bird.line = ""; bird.helpers = 0; return bird }
            sitting += dozers
        }
        stage.show(perched: sitting, extra: max(0, deck.count - fits),
                   you: you.flatMap { agent -> StageBird? in
                       guard agent.state != .needsYou else { return nil }
                       var bird = stageBird(agent)
                       if agent.state == .resting { bird.mood = .idle; bird.line = "Your turn" }
                       return bird
                   }, needy: needy.map(stageBird),
                   state: HomeState(eggs: doneLog.count, working: working, needs: !needy.isEmpty, t: now.timeIntervalSinceReferenceDate * 1000))
        watchUsage(now)
        statusItem.button?.image = birdImage(kind: you.map { kind(of: $0.id) } ?? "chicken", height: 18)
        let busy = all.filter { $0.state == .working || $0.state == .thinking }.count
        statusItem.button?.title = !needy.isEmpty ? " \(needy.count) need\(needy.count == 1 ? "s" : "") you" : (busy > 0 ? " \(busy)" : "")
    }

    // ---- Your Claude Code plug-in ----
    /// When the plug-in falls behind: Settings shows the line that updates it, and the home says so once per version.
    private func notePlugin(_ behind: Bool) {
        if behind != pluginBehind {
            pluginBehind = behind
            connectAt = .distantPast
            pushCenter()
        }
        // The sign rolls down once for each new plug-in version, after the welcome.
        let expected = PluginCheck.expected
        guard behind, defaults.string(forKey: "pluginNudged") != expected, defaults.bool(forKey: "welcomeDone") else { return }
        defaults.set(expected, forKey: "pluginNudged")
        stage.home.notice = (who: "Claude Code", kind: "owl", words: "Your plug-in has an update. Open Flockmind to get it.", until: Date().addingTimeInterval(12))
    }

    // ---- Your usage limit ----
    /// Warns once at 80% and once at 95% of a window (5-hour or weekly), and says when the limit is hit. The sign
    /// rolls down with it for a few seconds; the labels carry a small battery until the window resets.
    private func watchUsage(_ now: Date) {
        guard let usage = UsageMeter.read(), now.timeIntervalSince(usage.at) < 6 * 3600, let worst = usage.worst else {
            stage.home.battery = nil
            return
        }
        let used = worst.window.used
        stage.home.battery = used >= 80 ? used : nil
        let step = used >= 100 ? 100 : used >= 95 ? 95 : used >= 80 ? 80 : 0
        guard step > 0 else { return }
        let window = "\(worst.name)-\(Int(worst.window.resets?.timeIntervalSince1970 ?? 0))"
        var warned = defaults.dictionary(forKey: "usageWarned") as? [String: Int] ?? [:]
        guard (warned[window] ?? 0) < step else { return }
        warned = warned.filter { $0.key.hasPrefix(worst.name) ? $0.key == window : true }
        warned[window] = step
        defaults.set(warned, forKey: "usageWarned")
        var when = ""
        if let at = worst.window.resets {
            let f = DateFormatter(); f.dateStyle = Calendar.current.isDateInToday(at) ? .none : .short; f.timeStyle = .short
            when = f.string(from: at)
        }
        let words = step >= 100
            ? "You've hit your \(worst.name) limit. Your birds are out of juice\(when.isEmpty ? "" : " until \(when)")."
            : "You've used \(Int(used.rounded()))% of your \(worst.name) limit.\(when.isEmpty ? "" : " It resets at \(when).")"
        stage.home.notice = (who: "Usage", kind: "owl", words: words, until: now.addingTimeInterval(12))
        if soundsOn { choir.chirp("owl") }
    }

    // ---- Updates ----
    /// Installs a newer Perch when there is one, at a quiet moment: when no chat needs you.
    private func checkForUpdate(now: Bool = false, then: ((String) -> Void)? = nil) {
        updater.check(ready: { [weak self] in
            guard let self = self else { return false }
            return !self.live.contains { $0.state == .needsYou }
        }, now: now, done: { [weak self] words in then?(words); self?.pushCenter() })
    }

    @objc private func checkNow() {
        checkForUpdate(now: true) { words in
            let alert = NSAlert()
            alert.messageText = words
            alert.runModal()
        }
    }

    /// Gives a chat the name you want it to have in Perch.
    private func rename(_ id: String) {
        guard let agent = live.first(where: { $0.id == id }) else { return }
        let alert = NSAlert()
        alert.messageText = "Name this chat"
        alert.informativeText = "This is the name Flockmind shows on the sign and in the flock."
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
        pushCenter()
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
        if !runsFromApplications { return "Flockmind is running from Downloads, so your Mac ignores its permission. Fix it moves Flockmind to Applications." }
        return "Flockmind can't see which chat is open yet. Fix it clears the old permission and asks again."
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
            let target = URL(fileURLWithPath: "/Applications/" + Rename.appName)
            let fm = FileManager.default
            if fm.fileExists(atPath: target.path) { try? fm.trashItem(at: target, resultingItemURL: nil) }
            do {
                try fm.copyItem(at: Bundle.main.bundleURL, to: target)
            } catch {
                let alert = NSAlert()
                alert.messageText = "Flockmind couldn't move itself"
                alert.informativeText = "Drag Flockmind into your Applications folder, then open it from there."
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

    // ---- The Perch window ----
    private func moodName(_ state: AgentState) -> String {
        switch state { case .needsYou: return "needs"; case .working: return "working"; case .thinking: return "thinking"; case .finished: return "done"; case .resting, .limited: return "asleep" }
    }

    private func pushCenter() {
        guard center.window.isVisible else { return }
        let all = live
        let now = Date()
        let needy = all.filter { $0.state == .needsYou }
        let working = all.filter { $0.state == .working || $0.state == .thinking }
        let today = all.filter { a in !needy.contains { $0.id == a.id } && !working.contains { $0.id == a.id } && now.timeIntervalSince(a.lastActive) < 12 * 3600 }
        let earlier = all.filter { a in !needy.contains { $0.id == a.id } && !working.contains { $0.id == a.id } && !today.contains { $0.id == a.id } && now.timeIntervalSince(a.lastActive) < 7 * 86_400 }
        let row: (Agent) -> [String: Any] = { agent in
            let bird = self.stageBird(agent)
            let mine = self.doneLog.filter { $0.id == agent.id }
            var meta: [String] = []
            if !mine.isEmpty { meta.append(mine.count == 1 ? "1 done today" : "\(mine.count) done today") }
            if agent.helpers > 0 { meta.append(agent.helpers == 1 ? "1 helper out" : "\(agent.helpers) helpers out") }
            let line: String
            switch agent.state {
            case .needsYou: line = agent.task.isEmpty ? "Waiting for your OK" : "Waiting for your OK · \(agent.task)"
            case .resting: line = now.timeIntervalSince(agent.lastActive) < 3600 ? "Resting · \(ago(agent.lastActive))" : "Last used \(ago(agent.lastActive))"
            case .finished: line = agent.answered ? "Your turn" : agent.summary.isEmpty ? "Done \(ago(agent.lastActive)). Your turn" : agent.summary
            default: line = bird.line
            }
            return ["id": agent.id, "name": agent.title, "kind": bird.kind, "mood": self.moodName(agent.state), "line": line,
                    "cls": agent.state == .needsYou ? "needs" : (agent.state == .working || agent.state == .thinking ? "working" : ""),
                    "meta": meta.joined(separator: " · "),
                    "done": mine.reversed().map { ["text": $0.text, "at": self.stamps.string(from: $0.at)] }]
        }
        var groups: [[String: Any]] = []
        if !needy.isEmpty { groups.append(["title": "Needs you", "rows": needy.map(row)]) }
        if !working.isEmpty { groups.append(["title": "Working now", "rows": working.map(row)]) }
        if !today.isEmpty { groups.append(["title": "Used today", "rows": today.map(row)]) }
        if !earlier.isEmpty { groups.append(["title": "Earlier this week", "rows": earlier.map(row)]) }
        var summary: [String] = []
        if !working.isEmpty { summary.append("\(working.count) working") }
        if !needy.isEmpty { summary.append("\(needy.count) need\(needy.count == 1 ? "s" : "") you") }
        summary.append("\(doneLog.count) done today")
        let eggsEver = defaults.integer(forKey: "eggsEver")
        if Date().timeIntervalSince(connectAt) > 3 { connectCache = Connectors.status(pluginBehind: pluginBehind); connectAt = Date() }
        center.push([
            "welcome": !defaults.bool(forKey: "welcomeDone"),
            "play": ["murmurOut": stage.murmur.isOut, "bestToss": defaults.integer(forKey: "bestToss"), "bestStack": defaults.integer(forKey: "bestStack")] as [String: Any],
            "connect": connectCache,
            "summary": summary.joined(separator: " · "),
            "groups": groups,
            "home": stage.home.theme.key,
            "settings": [
                "live": reports.status, "liveOk": reports.isLive, "hasKey": !reports.key.isEmpty,
                "relay": defaults.string(forKey: "server") ?? "",
                "sounds": soundsOn, "autoDance": autoDance, "side": stage.side.rawValue,
                "mode": stage.mode.rawValue, "home": stage.home.theme.key,
                "homes": homeThemes.map { ["key": $0.key, "name": $0.name, "note": $0.note] },
                "follow": watchScreen, "access": watcher.isAllowed, "accessWhy": accessReason(),
                "size": stage.unit == 2 ? "small" : "normal", "shown": !stage.hidden,
                "version": "Flockmind 1.1 (build \(updater.build))", "update": updater.status,
                "pluginBehind": pluginBehind,
            ] as [String: Any],
            "birds": ["kinds": kindOrder.map { ["key": $0, "name": allSpecies[$0]?.name ?? $0, "rare": allSpecies[$0]?.rare ?? false] },
                      "eggsEver": eggsEver, "unlocked": phoenixUnlocked] as [String: Any],
        ])
    }

    /// What Perch read from the AI app in front, as text, for checking by eye.
    private func seenReport() -> String {
        guard let chat = open.first(where: { $0.key == frontKey }) ?? open.first else { return "Flockmind sees no chat in an AI app right now. Open a chat in Claude or ChatGPT." }
        var lines = [
            "App: \(chat.app) (\(chat.bundleId))",
            "Chat name Flockmind chose: \(chat.title.isEmpty ? "none" : chat.title)",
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
        case "go":
            if let id = message["id"] as? String { openChat(id) }
        case "bird":
            guard let id = message["id"] as? String, let kind = message["kind"] as? String, let picked = allSpecies[kind] else { return }
            if picked.rare && !phoenixUnlocked { NSSound.beep(); return }
            var given = birds
            let mine = given[id] ?? "chicken"
            // Someone else has that bird: they swap, so there are still no twins.
            if let other = given.first(where: { $0.key != id && $0.value == kind }) { given[other.key] = mine }
            given[id] = kind
            birds = given
            refreshBird()
            pushCenter()
        case "mode":
            if let raw = message["mode"] as? String, let mode = BirdMode(rawValue: raw) {
                stage.mode = mode
                defaults.set(raw, forKey: "mode")
                pushCenter()
            }
        case "home":
            if let key = message["home"] as? String {
                stage.home.theme = homeTheme(key)
                defaults.set(key, forKey: "home")
                stage.apply()
                pushCenter()
            }
        case "size":
            let small = (message["size"] as? String) == "small"
            defaults.set(small ? "small" : "normal", forKey: "size")
            stage.unit = small ? 2 : 3
            pushCenter()
        case "shown":
            let shown = message["on"] as? Bool ?? true
            stage.hidden = !shown
            defaults.set(shown ? "pinned" : "hidden", forKey: "place")
            pushCenter()
        case "follow":
            let on = message["on"] as? Bool ?? false
            defaults.set(on, forKey: "watchScreen")
            if !on { open = []; frontKey = "" } else if !watcher.isAllowed { fixAccess() }
            afterNews()
        case "fixAccess":
            fixAccess()
        case "rename":
            if let id = message["id"] as? String { rename(id) }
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
        case "checkUpdates":
            checkNow()
        case "connect":
            guard let key = message["key"] as? String else { return }
            let words = Connectors.connect(key)
            connectAt = .distantPast
            pushCenter()
            if let words = words { say(words) }
        case "sounds":
            let on = message["on"] as? Bool ?? true
            defaults.set(on, forKey: "sounds")
            choir.on = on
            if on { choir.chirp("canary") }
            pushCenter()
        case "autoDance":
            defaults.set(message["on"] as? Bool ?? true, forKey: "autoDance")
            pushCenter()
        case "side":
            stage.side = (message["side"] as? String) == "left" ? .left : .right
            defaults.set(stage.side.rawValue, forKey: "side")
            pushCenter()
        case "murmur":
            stage.toggleMurmuration()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in self?.pushCenter() }
        case "dance":
            danceNow()
        case "chirp":
            let was = choir.on
            choir.on = true
            choir.chirp(kindOrder.randomElement() ?? "canary")
            choir.on = was
        case "welcomeDone":
            defaults.set(true, forKey: "welcomeDone")
            pushCenter()
        case "welcomeAgain":
            defaults.set(false, forKey: "welcomeDone")
            pushCenter()
        case "relay":
            reports.saveServer(message["url"] as? String ?? "")
            fetchReports()
            pushCenter()
        case "deployRelay":
            NSWorkspace.shared.open(Connectors.deployURL)
        case "copyKey", "copyFingerprint":
            // Perch makes the key the first time it's needed, keeps it in a file only you can read, and copies it.
            if reports.key.isEmpty { reports.saveKey(Connectors.newKey()) }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(message["type"] as? String == "copyKey" ? reports.key : Connectors.fingerprint(reports.key), forType: .string)
            pushCenter()
        case "copySeen":
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(seenReport(), forType: .string)
        default:
            break
        }
    }

    private func say(_ words: String) {
        let alert = NSAlert()
        alert.messageText = words
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    @objc private func openCenter() {
        center.show()
        pushCenter()
    }

    @objc private func toggleShown() {
        stage.hidden.toggle()
        defaults.set(stage.hidden ? "hidden" : "pinned", forKey: "place")
        pushCenter()
    }

    // ---- Menus: the small bird at the top of the screen, the Dock, and Cmd+Q ----
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let open = NSMenuItem(title: "Open Flockmind", action: #selector(openCenter), keyEquivalent: "")
        open.target = self
        menu.addItem(open)
        let shown = NSMenuItem(title: stage.hidden ? "Show the flock" : "Hide the flock", action: #selector(toggleShown), keyEquivalent: "")
        shown.target = self
        menu.addItem(shown)
        let dance = NSMenuItem(title: "Dance", action: #selector(danceNow), keyEquivalent: "")
        dance.target = self
        menu.addItem(dance)
        let murmur = NSMenuItem(title: stage.murmur.isOut ? "Bring the flock home (⌥X)" : "Murmuration (⌥X)", action: #selector(murmuration), keyEquivalent: "")
        murmur.target = self
        menu.addItem(murmur)
        menu.addItem(.separator())
        let update = NSMenuItem(title: "Check for updates", action: #selector(checkNow), keyEquivalent: "")
        update.target = self
        menu.addItem(update)
        let version = NSMenuItem(title: "Flockmind 1.1 (build \(updater.build)) · \(updater.status)", action: nil, keyEquivalent: "")
        version.isEnabled = false
        menu.addItem(version)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit Flockmind", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
    }

    /// Clicking the Dock icon brings the Perch window back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openCenter()
        return true
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        let shown = NSMenuItem(title: stage.hidden ? "Show the flock" : "Hide the flock", action: #selector(toggleShown), keyEquivalent: "")
        shown.target = self
        menu.addItem(shown)
        return menu
    }

    /// The menu at the top of the screen while Perch is in front, so Cmd+Q works like any app.
    private func buildMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appMenu = NSMenu()
        let open = NSMenuItem(title: "Open Flockmind", action: #selector(openCenter), keyEquivalent: "o")
        open.target = self
        appMenu.addItem(open)
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: "Quit Flockmind", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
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

    @objc private func murmuration() { stage.toggleMurmuration() }

    /// The dance: every kind of bird, the rare one only once it's earned.
    @objc private func danceNow() {
        // Every bird dances; Vesper, the 100-task bird, is always the DJ.
        stage.dance.sound = soundsOn
        stage.playDance(kinds: kindOrder.filter { allSpecies[$0]?.rare != true })
    }
    private var lastDance = Date.distantPast
}

// Run by Claude Code as its status line ("Perch --statusline"): note the usage, show your own status line, and exit.
if CommandLine.arguments.count >= 2, CommandLine.arguments[1] == "--statusline" {
    UsageMeter.runStatusLine()
    exit(0)
}

// Run by Codex or Cursor on each step ("Perch --report codex"): write one report and exit, with no window.
if CommandLine.arguments.count >= 3, CommandLine.arguments[1] == "--report" {
    HookReporter.run(app: ["cursor", "gemini"].contains(CommandLine.arguments[2]) ? CommandLine.arguments[2] : "codex")
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
