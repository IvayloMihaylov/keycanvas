import AppKit

// ─────────────────────────────────────────────────────────────────────────────
//  SettingsWindow.swift — the Settings window (Cmd+,).
//  API keys for Google Gemini and OpenAI, which one is asked first, and how the
//  AI drawing behaves.
// ─────────────────────────────────────────────────────────────────────────────

private final class TopDownView: NSView {
    override var isFlipped: Bool { true }       // lets the rows be placed from the top down
}

final class SettingsWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let banner = NSTextField(wrappingLabelWithString: "")
    private let geminiField = NSSecureTextField()
    private let openaiField = NSSecureTextField()
    private let geminiState = NSTextField(labelWithString: "")
    private let openaiState = NSTextField(labelWithString: "")
    private let firstPopup = NSPopUpButton()
    private let piecePopup = NSPopUpButton()
    private let seeCheck = NSButton(checkboxWithTitle: "Let the AI see the canvas (sends a small picture of it with each request)", target: nil, action: nil)
    private let notesCheck = NSButton(checkboxWithTitle: "Show the AI's title and note on the canvas", target: nil, action: nil)
    private let directionField = NSTextField()
    private let geminiModel = NSTextField()
    private let openaiModel = NSTextField()
    private let status = NSTextField(wrappingLabelWithString: "")
    private var buttons: [NSButton] = []
    private let pieceChoices = [60, 120, 300, 600]

    func show(message: String? = nil) {
        if window == nil { build() }
        load()
        banner.stringValue = message ?? "AI drawing: press Cmd+I in the canvas window to start or stop it. It needs one of the two keys below."
        status.stringValue = AppSettings.shared.keyProblem ?? ""
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Building the window

    private func build() {
        let width: CGFloat = 580
        let height: CGFloat = 664
        let edge: CGFloat = 24
        let inner = width - 2 * edge
        let content = TopDownView(frame: NSRect(x: 0, y: 0, width: width, height: height))

        func place(_ view: NSView, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) {
            view.frame = NSRect(x: x, y: y, width: w, height: h)
            content.addSubview(view)
        }
        func heading(_ text: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat) {
            let label = NSTextField(labelWithString: text)
            label.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
            place(label, x, y, w, 18)
        }
        func button(_ title: String, _ action: Selector, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat) -> NSButton {
            let made = NSButton(title: title, target: self, action: action)
            made.bezelStyle = .rounded
            place(made, x, y, w, 30)
            buttons.append(made)
            return made
        }

        banner.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        place(banner, edge, 16, inner, 36)

        heading("Google Gemini API key", edge, 60, 220)
        geminiState.alignment = .right
        geminiState.textColor = .secondaryLabelColor
        place(geminiState, edge + 220, 60, inner - 220, 18)
        place(geminiField, edge, 82, inner, 24)

        heading("OpenAI API key", edge, 120, 220)
        openaiState.alignment = .right
        openaiState.textColor = .secondaryLabelColor
        place(openaiState, edge + 220, 120, inner - 220, 18)
        place(openaiField, edge, 142, inner, 24)

        let links = NSTextField(labelWithString: "")
        links.allowsEditingTextAttributes = true
        links.isSelectable = true
        let linkText = NSMutableAttributedString()
        let plain: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor]
        func link(_ title: String, _ address: String) {
            var attributes = plain
            attributes[.link] = URL(string: address)
            linkText.append(NSAttributedString(string: title, attributes: attributes))
        }
        linkText.append(NSAttributedString(string: "Where to get a key:  ", attributes: plain))
        link("Google AI Studio", "https://aistudio.google.com/apikey")
        linkText.append(NSAttributedString(string: "   ·   ", attributes: plain))
        link("OpenAI Platform", "https://platform.openai.com/account/api-keys")
        links.attributedStringValue = linkText
        place(links, edge, 170, inner, 16)

        heading("Ask first", edge, 200, 150)
        firstPopup.addItems(withTitles: ["Google Gemini (OpenAI as backup)", "OpenAI (Google Gemini as backup)"])
        place(firstPopup, edge + 150, 195, 300, 26)

        heading("New piece every", edge, 236, 150)
        piecePopup.addItems(withTitles: ["1 minute", "2 minutes", "5 minutes", "10 minutes"])
        place(piecePopup, edge + 150, 231, 300, 26)

        place(seeCheck, edge, 270, inner, 20)
        place(notesCheck, edge, 296, inner, 20)

        heading("Direction for the AI (optional)", edge, 332, inner)
        directionField.placeholderString = "For example: calm, deep-sea colours, slow spirals. Leave empty to let it choose."
        directionField.usesSingleLineMode = false
        directionField.cell?.wraps = true
        directionField.cell?.isScrollable = false
        place(directionField, edge, 354, inner, 46)

        heading("Gemini model", edge, 414, 200)
        heading("OpenAI model", edge + inner / 2 + 8, 414, 200)
        place(geminiModel, edge, 436, inner / 2 - 8, 24)
        place(openaiModel, edge + inner / 2 + 8, 436, inner / 2 - 8, 24)

        status.isSelectable = true
        status.font = NSFont.systemFont(ofSize: 12)
        place(status, edge, 472, inner, 88)

        _ = button("Remove saved keys", #selector(removeKeys), edge, 566, 160)
        _ = button("Save and test", #selector(saveAndTest), width - edge - 100 - 12 - 130, 566, 130)
        let save = button("Save", #selector(saveOnly), width - edge - 100, 566, 100)
        save.keyEquivalent = "\r"

        let note = NSTextField(wrappingLabelWithString:
            "Keys are kept in this Mac's Keychain. With a key saved, AI drawing sends your direction text and, if ticked above, a small picture of the canvas to Google or OpenAI. Nothing is sent unless AI drawing is on or you press Save and test.")
        note.font = NSFont.systemFont(ofSize: 11)
        note.textColor = .secondaryLabelColor
        place(note, edge, 608, inner, 44)

        let made = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        made.title = "KeyCanvas Settings"
        made.isReleasedWhenClosed = false
        made.contentView = content
        made.delegate = self
        made.center()
        window = made
    }

    private func describe(_ key: String) -> String {
        key.isEmpty ? "No key saved" : "Key saved, ending in \(key.suffix(4))"
    }

    private func load() {
        let settings = AppSettings.shared
        let gemini = settings.key(.gemini)
        let openai = settings.key(.openai)
        geminiField.stringValue = ""
        openaiField.stringValue = ""
        geminiField.placeholderString = gemini.isEmpty ? "Paste the key here" : "Leave empty to keep the saved key"
        openaiField.placeholderString = openai.isEmpty ? "Paste the key here" : "Leave empty to keep the saved key"
        geminiState.stringValue = describe(gemini)
        openaiState.stringValue = describe(openai)
        firstPopup.selectItem(at: settings.first == .openai ? 1 : 0)
        let seconds = settings.pieceSeconds
        let nearest = pieceChoices.indices.min { abs(pieceChoices[$0] - seconds) < abs(pieceChoices[$1] - seconds) } ?? 1
        piecePopup.selectItem(at: nearest)
        seeCheck.state = settings.sendPicture ? .on : .off
        notesCheck.state = settings.showNotes ? .on : .off
        directionField.stringValue = settings.direction
        geminiModel.stringValue = settings.model(.gemini)
        openaiModel.stringValue = settings.model(.openai)
    }

    // MARK: - Buttons

    /// Saves everything in the window. Returns false (and says why) if a key looks wrong.
    private func save() -> Bool {
        let settings = AppSettings.shared
        let typedGemini = geminiField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let typedOpenAI = openaiField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        for (name, key) in [("Google Gemini", typedGemini), ("OpenAI", typedOpenAI)] where !key.isEmpty {
            if key.count < 10 || key.count > 300 || key.contains(where: { $0.isWhitespace }) {
                status.stringValue = "The \(name) key does not look right. Paste it again, with no spaces or line breaks."
                return false
            }
        }
        if !typedGemini.isEmpty || !typedOpenAI.isEmpty {
            let saved = settings.setKeys(gemini: typedGemini.isEmpty ? settings.key(.gemini) : typedGemini,
                                         openai: typedOpenAI.isEmpty ? settings.key(.openai) : typedOpenAI)
            if !saved {
                status.stringValue = settings.keyProblem ?? "The keys could not be saved."
                return false
            }
        }
        settings.first = firstPopup.indexOfSelectedItem == 1 ? .openai : .gemini
        settings.pieceSeconds = pieceChoices[min(max(piecePopup.indexOfSelectedItem, 0), pieceChoices.count - 1)]
        settings.sendPicture = seeCheck.state == .on
        settings.showNotes = notesCheck.state == .on
        settings.direction = directionField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        settings.setModel(.gemini, geminiModel.stringValue)
        settings.setModel(.openai, openaiModel.stringValue)
        load()
        return true
    }

    @objc private func saveOnly() {
        if save() {
            status.stringValue = "Saved."
        }
    }

    @objc private func removeKeys() {
        let settings = AppSettings.shared
        if settings.setKeys(gemini: "", openai: "") {
            load()
            status.stringValue = "Both keys were removed from this Mac."
        } else {
            status.stringValue = settings.keyProblem ?? "The keys could not be removed."
        }
    }

    /// Saves, then asks each AI that has a key to compose one piece, and reports what came back.
    @objc private func saveAndTest() {
        guard save() else { return }
        let settings = AppSettings.shared
        let order = settings.order
        guard !order.isEmpty else {
            status.stringValue = "Saved. There is no key to test yet: paste a Google Gemini or OpenAI key first."
            return
        }
        for button in buttons { button.isEnabled = false }
        status.stringValue = "Saved. Testing… this can take up to a minute."
        let system = AIDirector.instructions(seconds: settings.pieceSeconds)
        let user = AIDirector.request(size: CGSize(width: 1200, height: 800), hasInk: false,
                                      seconds: settings.pieceSeconds, recent: [], direction: settings.direction)
        let asks = order.map { ($0, settings.key($0), settings.model($0)) }
        Task {
            var lines: [String] = []
            for (provider, key, model) in asks {
                let answer = await AIClient.ask(provider, key: key, model: model, system: system, user: user, jpeg: nil)
                if answer.ok, let plan = AIDirector.parse(answer.text, by: provider.label) {
                    lines.append("\(provider.label) works (model \(answer.model)). It proposed “\(plan.title)”, \(plan.steps.count) steps.")
                } else if answer.ok {
                    lines.append("\(provider.label) answered (model \(answer.model)), but not with a plan the canvas can play.")
                } else {
                    lines.append(answer.error)
                }
            }
            let report = lines.joined(separator: "\n")
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                for button in self.buttons { button.isEnabled = true }
                self.status.stringValue = report
            }
        }
    }
}

// Only ever used on the main thread; this tells the compiler so.
extension SettingsWindowController: @unchecked Sendable {}
