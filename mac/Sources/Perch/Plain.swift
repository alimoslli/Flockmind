import Foundation

// Plain words. Agents name their work in programmer's words ("Refactor auth middleware and add e2e tests").
// Perch says what that meant, the way you'd say it to a friend ("Tidied up the sign-in and added checks").
// It is a fixed word list that runs on your Mac: no AI, nothing is sent anywhere.

enum Plain {
    /// Programmer's words and what they mean. Longer phrases first, so "pull request" wins over "request".
    static let words: [(String, String)] = [
        ("commit and push", "save and send up"), ("push to main", "put live"), ("merge to main", "put live"), ("merge into main", "put live"),
        ("pull request", "change for review"), ("code review", "review"), ("compile-check", "check it builds"), ("compile check", "check it builds"),
        ("type-check", "check the code"), ("typecheck", "check the code"), ("type check", "check the code"),
        ("unit tests", "checks"), ("unit test", "check"), ("e2e tests", "full checks"), ("end-to-end tests", "full checks"), ("test suite", "checks"),
        ("integration tests", "checks"), ("tests", "checks"), ("test", "check"),
        ("environment variables", "settings"), ("environment variable", "setting"), ("env vars", "settings"), ("env var", "setting"),
        ("edge cases", "rare cases"), ("edge case", "rare case"), ("rate limits", "limits"), ("rate limit", "limit"),
        ("race condition", "timing problem"), ("memory leak", "slow-down problem"), ("dead code", "unused parts"),
        ("subagents", "helpers"), ("subagent", "helper"), ("sub-agents", "helpers"), ("sub-agent", "helper"),
        ("regression", "something that broke"), ("bugs", "problems"), ("bug", "problem"), ("hotfix", "quick fix"),
        ("refactoring", "tidying up"), ("refactored", "tidied up"), ("refactor", "tidy up"),
        ("implementation", "build"), ("implementing", "building"), ("implemented", "built"), ("implement", "build"),
        ("deploying", "putting live"), ("deployed", "put live"), ("deployment", "launch"), ("deploy", "put live"),
        ("debugging", "looking into"), ("debug", "look into"), ("scaffolding", "setting up"), ("scaffold", "set up"),
        ("optimizing", "speeding up"), ("optimize", "speed up"), ("performance", "speed"), ("perf", "speed"), ("latency", "delay"),
        ("dependencies", "add-ons"), ("dependency", "add-on"), ("deps", "add-ons"),
        ("repository", "project"), ("repo", "project"), ("codebase", "project"), ("branch", "draft"),
        ("committing", "saving"), ("committed", "saved"), ("commits", "saves"), ("commit", "save"),
        ("merging", "combining"), ("merged", "combined"), ("merge", "combine"), ("pushing", "sending up"), ("pushed", "sent up"),
        ("authentication", "sign-in"), ("authorization", "permissions"), ("oauth", "sign-in"), ("auth", "sign-in"), ("login", "sign-in"),
        ("endpoints", "connections"), ("endpoint", "connection"), ("api", "connection"), ("apis", "connections"), ("webhook", "alert"),
        ("database migration", "database update"), ("migrations", "database updates"), ("migration", "database update"),
        ("schema", "data layout"), ("config", "settings"), ("configuration", "settings"), ("cron job", "scheduled job"), ("cron", "scheduled job"),
        ("frontend", "screens"), ("front-end", "screens"), ("backend", "behind-the-scenes part"), ("back-end", "behind-the-scenes part"),
        ("ui", "screen"), ("ux", "feel"), ("components", "pieces"), ("component", "piece"), ("modal", "pop-up"),
        ("ci", "automatic checks"), ("pipeline", "process"), ("linting", "tidy check"), ("lint", "tidy check"),
        ("cli", "terminal"), ("sdk", "toolkit"), ("json", "data"), ("yaml", "settings"), ("toml", "settings"), ("payload", "message"),
        ("parsing", "reading"), ("parse", "read"), ("regex", "pattern"), ("cache", "saved copy"), ("caching", "saving copies"),
        ("stub", "placeholder"), ("mock", "stand-in"), ("mocks", "stand-ins"), ("boilerplate", "basics"), ("pr", "change for review"),
    ]

    /// Done words: a step in progress ("Fixing", "Fix") as finished ("Fixed").
    static let past: [String: String] = [
        "add": "Added", "build": "Built", "write": "Wrote", "fix": "Fixed", "make": "Made", "run": "Ran", "check": "Checked",
        "update": "Updated", "create": "Created", "read": "Read", "set": "Set", "send": "Sent", "save": "Saved", "look": "Looked",
        "find": "Found", "move": "Moved", "remove": "Removed", "delete": "Deleted", "clean": "Cleaned", "tidy": "Tidied", "draft": "Drafted",
        "research": "Researched", "design": "Designed", "plan": "Planned", "review": "Reviewed", "get": "Got", "put": "Put", "test": "Tested",
        "speed": "Sped", "combine": "Combined", "rename": "Renamed", "show": "Showed", "hide": "Hid", "draw": "Drew", "ship": "Shipped",
        "publish": "Published", "start": "Started", "finish": "Finished", "explain": "Explained", "answer": "Answered", "ask": "Asked",
        "tell": "Told", "change": "Changed", "keep": "Kept", "let": "Let", "turn": "Turned", "open": "Opened", "close": "Closed",
        "connect": "Connected", "release": "Released", "restore": "Restored", "replace": "Replaced", "rewrite": "Rewrote", "split": "Split",
        "verify": "Checked", "confirm": "Confirmed", "investigate": "Looked into", "explore": "Explored", "list": "Listed", "load": "Loaded",
        "edit": "Edited", "copy": "Copied", "bump": "Raised", "upgrade": "Upgraded", "install": "Installed", "configure": "Set up",
        "wire": "Hooked up", "port": "Moved", "handle": "Handled", "support": "Supported", "improve": "Improved", "polish": "Polished",
        "simplify": "Simplified", "summarize": "Summed up", "send up": "Sent up", "put live": "Put live", "look into": "Looked into",
    ]

    /// What a chat is doing or did, in plain words. Never longer than `max` letters.
    static func say(_ text: String, max: Int = 60) -> String {
        var t = " " + text + " "
        // Things a person doesn't need to read: links, code in backticks, paths, file names, ids and issue numbers.
        t = t.replacingOccurrences(of: "https?://\\S+", with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: "`[^`]*`", with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\([^)]*[/_.=:][^)]*\\)", with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?<=\\s)[~./]?[\\w.-]+(/[\\w.-]+)+/?(?=[\\s,.;:]|$)", with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?<=\\s)[\\w-]+\\.(swift|js|mjs|ts|tsx|jsx|py|rb|go|rs|json|md|yml|yaml|toml|html|css|sh|txt|sql|plist)(?=[\\s,.;:]|$)", with: " ", options: [.regularExpression, .caseInsensitive])
        // Code names like "assertOwned" (but not "iPhone" or "macOS").
        t = t.replacingOccurrences(of: "(?<=\\s)[a-z]{2,}[A-Z][a-z]+[A-Za-z]*(?=[\\s,.;:]|$)", with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?<=\\s)\\w+_\\w+(?=[\\s,.;:]|$)", with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: "#\\d+|\\b[0-9a-f]{7,}\\b", with: " ", options: .regularExpression)
        // Programmer's words to everyday ones, whole words only.
        for (from, to) in words {
            let pattern = "(?<![\\w-])" + NSRegularExpression.escapedPattern(for: from) + "(?![\\w-])"
            t = t.replacingOccurrences(of: pattern, with: to, options: [.regularExpression, .caseInsensitive])
        }
        t = t.replacingOccurrences(of: "\\s+([,.;:])", with: "$1", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:-–—"))
        t = t.replacingOccurrences(of: "\\b(the|a|an|and|to|of|for|in|on|with)( \\1\\b)+", with: "$1", options: [.regularExpression, .caseInsensitive])
        // Words left hanging where a file name or code was taken out ("Fix the problem in").
        while let r = t.range(of: "\\s+(in|on|at|to|for|from|with|of|and|or|the|a|an|via|into)$", options: [.regularExpression, .caseInsensitive]) { t.removeSubrange(r) }
        if t.count > max {
            // Cut at a word, never in the middle of one.
            let cut = t.prefix(max)
            t = (cut.range(of: " ", options: .backwards).map { String(cut[..<$0.lowerBound]) } ?? String(cut)).trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:-"))
        }
        while let r = t.range(of: "\\s+(in|on|at|to|for|from|with|of|and|or|the|a|an|via|into)$", options: [.regularExpression, .caseInsensitive]) { t.removeSubrange(r) }
        guard let first = t.first else { return "" }
        return first.uppercased() + t.dropFirst()
    }

    /// The same, said as finished: "Fixing the sign-in" → "Fixed the sign-in".
    static func done(_ text: String, max: Int = 60) -> String {
        let s = say(text, max: max)
        guard !s.isEmpty else { return "" }
        let lower = s.lowercased()
        // Two-word verbs first ("set up", "look into").
        for (verb, did) in past where verb.contains(" ") {
            for form in [verb, ing(verb)] where lower.hasPrefix(form + " ") || lower == form {
                return did + s.dropFirst(form.count)
            }
        }
        let firstWord = String(lower.prefix { $0.isLetter })
        for (verb, did) in past where !verb.contains(" ") {
            if firstWord == verb || firstWord == ing(verb) || firstWord == verb + "s" {
                return did + s.dropFirst(firstWord.count)
            }
        }
        return s
    }

    /// "fix" → "fixing", "make" → "making", "run" → "running".
    static func ing(_ verb: String) -> String {
        let parts = verb.split(separator: " ", maxSplits: 1).map(String.init)
        var v = parts[0]
        let rest = parts.count > 1 ? " " + parts[1] : ""
        if v.hasSuffix("ie") { v = String(v.dropLast(2)) + "y" }
        else if v.hasSuffix("e") && !v.hasSuffix("ee") && v.count > 2 { v.removeLast() }
        else if ["run", "set", "get", "put", "ship", "plan", "split", "let", "stop", "drop", "wrap"].contains(v) { v += String(v.last!) }
        return v + "ing" + rest
    }
}
