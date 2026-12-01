import AppKit

// The Perch window: what opens when you start Perch or click its Dock icon.
// It lists your agents in a few plain words and holds the few controls there are.

final class HomeWindow: NSObject, NSWindowDelegate {
    let window: NSWindow
    private let list = NSStackView()
    private let placePicker = NSPopUpButton(frame: .zero, pullsDown: false)
    private let places: [(Place, String)] = [(.cursor, "By my cursor"), (.top, "Top of the screen"), (.corner, "Bottom right corner"), (.hidden, "Hidden")]

    var onPlace: ((Place) -> Void)?
    var onQuit: (() -> Void)?

    override init() {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 480),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false)
        super.init()
        window.title = "Perch"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()

        let title = NSTextField(labelWithString: "Your agents")
        title.font = .systemFont(ofSize: 18, weight: .bold)

        list.orientation = .vertical
        list.alignment = .leading
        list.spacing = 10

        let whereLabel = NSTextField(labelWithString: "Where the bird sits")
        whereLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        for (_, name) in places { placePicker.addItem(withTitle: name) }
        placePicker.target = self
        placePicker.action = #selector(placeChanged)

        let note = NSTextField(wrappingLabelWithString: "Perch only looks. It never sends anything to an agent. Right now it sees Claude Code that runs on this Mac.")
        note.font = .systemFont(ofSize: 12)
        note.textColor = .secondaryLabelColor

        let quit = NSButton(title: "Quit Perch", target: self, action: #selector(quitPressed))
        quit.bezelStyle = .rounded

        let column = NSStackView(views: [title, list, whereLabel, placePicker, note, quit])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 12
        column.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        column.translatesAutoresizingMaskIntoConstraints = false
        column.setCustomSpacing(20, after: list)

        let content = NSView()
        content.addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            column.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            column.topAnchor.constraint(equalTo: content.topAnchor),
            column.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor),
            note.widthAnchor.constraint(equalToConstant: 360),
        ])
        window.contentView = content
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func setPlace(_ place: Place) {
        if let index = places.firstIndex(where: { $0.0 == place }) { placePicker.selectItem(at: index) }
    }

    /// Fills the list again from what Perch last read.
    func update(agents: [Agent], kindOf: (Agent) -> String) {
        for view in list.arrangedSubviews { list.removeArrangedSubview(view); view.removeFromSuperview() }
        if agents.isEmpty {
            let empty = NSTextField(wrappingLabelWithString: "No Claude Code agents have run on this Mac in the last two days. Start one in Claude Code on this Mac and it shows up here.")
            empty.textColor = .secondaryLabelColor
            empty.widthAnchor.constraint(equalToConstant: 360).isActive = true
            list.addArrangedSubview(empty)
            return
        }
        for agent in agents.prefix(8) {
            let picture = NSImageView(image: birdImage(kind: kindOf(agent), height: 40))
            picture.widthAnchor.constraint(equalToConstant: 32).isActive = true
            picture.heightAnchor.constraint(equalToConstant: 40).isActive = true

            let state: String
            switch agent.state {
            case .working: state = "Working now"
            case .thinking: state = "Thinking"
            case .finished: state = "Finished"
            case .resting: state = "Resting"
            }
            let name = NSTextField(labelWithString: "\(agent.title)  ·  \(state)")
            name.font = .systemFont(ofSize: 13, weight: .semibold)
            name.lineBreakMode = .byTruncatingTail

            let busy = agent.state == .working || agent.state == .thinking
            var words = busy ? (agent.step.isEmpty ? "Working right now." : "\(agent.step).") : "Last worked \(ago(agent.lastActive))."
            if agent.eggs > 0 { words += agent.eggs == 1 ? " 1 task finished." : " \(agent.eggs) tasks finished." }
            let detail = NSTextField(labelWithString: words)
            detail.font = .systemFont(ofSize: 12)
            detail.textColor = .secondaryLabelColor
            detail.lineBreakMode = .byTruncatingTail

            let text = NSStackView(views: [name, detail])
            text.orientation = .vertical
            text.alignment = .leading
            text.spacing = 2
            text.widthAnchor.constraint(lessThanOrEqualToConstant: 310).isActive = true

            let row = NSStackView(views: [picture, text])
            row.orientation = .horizontal
            row.alignment = .centerY
            row.spacing = 10
            list.addArrangedSubview(row)
        }
    }

    @objc private func placeChanged() {
        let index = placePicker.indexOfSelectedItem
        if index >= 0 && index < places.count { onPlace?(places[index].0) }
    }

    @objc private func quitPressed() { onQuit?() }
}
