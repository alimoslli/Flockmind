import AppKit
import WebKit

// The control center: every agent as a bird on its wire, in a few plain words.
// It is the same page as Perch on the web, kept inside the app. The app sends it what it sees;
// the page sends back your choices (a bird you picked, where the bird sits).

final class ControlCenter: NSObject, WKScriptMessageHandler, NSWindowDelegate {
    let window: NSWindow
    private let web: WKWebView
    private var isReady = false
    private var waiting: String?

    /// A choice made in the page: its kind ("bird", "place", "access", "copySeen") and what came with it.
    var onMessage: (([String: Any]) -> Void)?

    override init() {
        let config = WKWebViewConfiguration()
        web = WKWebView(frame: NSRect(x: 0, y: 0, width: 980, height: 720), configuration: config)
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 980, height: 720),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false)
        super.init()
        config.userContentController.add(self, name: "perch")
        window.title = "FlockAgents"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 420, height: 480)
        window.delegate = self
        window.contentView = web
        window.center()
        load()
    }

    private func load() {
        guard let url = Bundle.main.url(forResource: "control", withExtension: "html"),
              let page = try? String(contentsOf: url, encoding: .utf8) else {
            web.loadHTMLString("<body style='font: 15px system-ui; padding: 2rem'>FlockAgents could not find its own page. Download FlockAgents again.</body>", baseURL: nil)
            return
        }
        let head = "<!doctype html><html><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width,initial-scale=1\"><style>body{margin:0;font:14px system-ui}img{max-width:100%}[hidden]{display:none!important}</style></head><body>"
        // The birds are drawn by the same code as the preview page, kept beside the page.
        let birds = Bundle.main.url(forResource: "birds", withExtension: "js").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        let full = "<script>" + birds + "</script>" + page
        // Kept as a file of its own so the page remembers your settings between launches.
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Perch", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("control.html")
        if (try? (head + full + "</body></html>").write(to: file, atomically: true, encoding: .utf8)) != nil {
            web.loadFileURL(file, allowingReadAccessTo: folder)
        } else {
            web.loadHTMLString(head + full + "</body></html>", baseURL: nil)
        }
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// Hands the page what Perch sees now. Until the page says it is ready, the newest one waits.
    func push(_ payload: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: payload), let json = String(data: data, encoding: .utf8) else { return }
        if isReady { web.evaluateJavaScript("window.perchNative && window.perchNative(\(json))", completionHandler: nil) } else { waiting = json }
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
        if type == "ready" {
            isReady = true
            if let json = waiting { web.evaluateJavaScript("window.perchNative && window.perchNative(\(json))", completionHandler: nil) }
            waiting = nil
        }
        onMessage?(body)
    }
}
