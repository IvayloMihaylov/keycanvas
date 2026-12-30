import AppKit

// ─────────────────────────────────────────────────────────────────────────────
//  AppDelegate.swift — creates the window and the menu bar, and routes key
//  presses to the canvas.
//
//  The app opens in a normal window that can be resized, moved to any display
//  and switched to full screen (Ctrl+Cmd+F, the green button, or the View menu).
//  It keeps drawing when another app is in front, so it can run on one display
//  while you work on another.
// ─────────────────────────────────────────────────────────────────────────────

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    private var window: NSWindow?
    private var canvas: CanvasView?
    private let settings = SettingsWindowController()
    private var keyMonitor: Any?
    private var awakeToken: NSObjectProtocol?
    private var selfTest: SelfTest?

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenus()

        let size = Config.windowSize
        let canvas = CanvasView(frame: NSRect(origin: .zero, size: size))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = "KeyCanvas"
        window.backgroundColor = Config.background.nsColor
        window.appearance = NSAppearance(named: .darkAqua)
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.fullScreenPrimary]
        window.contentMinSize = Config.windowMinSize
        window.contentView = canvas
        window.delegate = self
        window.center()
        window.setFrameAutosaveName("KeyCanvasWindow")      // macOS remembers the size and place

        self.canvas = canvas
        self.window = window

        canvas.needsAIKey = { [weak self] in
            self?.settings.show(message: "To let the AI draw, paste a Google Gemini or OpenAI key below, then press Cmd+I again.")
        }
        canvas.aiChanged = { [weak self] in self?.updateTitle() }

        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(canvas)
        NSApp.activate(ignoringOtherApps: true)
        if Config.startFullScreen {
            window.toggleFullScreen(nil)
        }

        // Plain key presses in the canvas window go to the canvas (and are swallowed, so there
        // is no error beep). Cmd shortcuts go to the menu bar. Other windows, such as Settings,
        // get their own typing.
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self, event.window === self.window else { return event }
            if event.modifierFlags.contains(.command) { return event }
            self.canvas?.handle(event)
            return nil
        }

        if Config.keepDisplayAwake {
            awakeToken = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiated, .idleDisplaySleepDisabled],
                reason: "KeyCanvas is showing visuals")
        }

        // Developer check; does nothing in normal use.
        if let folder = ProcessInfo.processInfo.environment["KEYCANVAS_SELFTEST"], !folder.isEmpty {
            selfTest = SelfTest(folder: folder, window: window, canvas: canvas)
            selfTest?.run()
        }
    }

    // MARK: - Menu bar

    private func buildMenus() {
        let bar = NSMenu()

        func menu(_ title: String) -> NSMenu {
            let holder = NSMenuItem()
            let menu = NSMenu(title: title)
            holder.submenu = menu
            bar.addItem(holder)
            return menu
        }

        @discardableResult
        func item(_ menu: NSMenu, _ title: String, _ action: Selector?, _ key: String = "",
                  _ modifiers: NSEvent.ModifierFlags = [.command], target: AnyObject? = nil) -> NSMenuItem {
            let entry = NSMenuItem(title: title, action: action, keyEquivalent: key)
            entry.keyEquivalentModifierMask = modifiers
            entry.target = target
            menu.addItem(entry)
            return entry
        }

        let app = menu("KeyCanvas")
        item(app, "About KeyCanvas", #selector(NSApplication.orderFrontStandardAboutPanel(_:)))
        app.addItem(.separator())
        item(app, "Settings…", #selector(openSettings), ",", target: self)
        app.addItem(.separator())
        item(app, "Hide KeyCanvas", #selector(NSApplication.hide(_:)), "h")
        item(app, "Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option])
        item(app, "Show All", #selector(NSApplication.unhideAllApplications(_:)))
        app.addItem(.separator())
        item(app, "Quit KeyCanvas", #selector(NSApplication.terminate(_:)), "q")

        // Needed so Cmd+V works when pasting a key into the Settings window.
        let edit = menu("Edit")
        item(edit, "Cut", #selector(NSText.cut(_:)), "x")
        item(edit, "Copy", #selector(NSText.copy(_:)), "c")
        item(edit, "Paste", #selector(NSText.paste(_:)), "v")
        item(edit, "Select All", #selector(NSText.selectAll(_:)), "a")

        let view = menu("View")
        item(view, "Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.control, .command])

        let ai = menu("AI")
        item(ai, "Start AI Drawing", #selector(toggleAI), "i", target: self)
        ai.addItem(.separator())
        item(ai, "AI Settings…", #selector(openSettings), target: self)

        let windows = menu("Window")
        item(windows, "Minimize", #selector(NSWindow.performMiniaturize(_:)), "m")
        item(windows, "Zoom", #selector(NSWindow.performZoom(_:)))
        windows.addItem(.separator())
        item(windows, "Bring All to Front", #selector(NSApplication.arrangeInFront(_:)))

        NSApp.mainMenu = bar
        NSApp.windowsMenu = windows
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(toggleAI) {
            menuItem.title = canvas?.aiIsOn == true ? "Stop AI Drawing" : "Start AI Drawing"
        }
        return true
    }

    @objc private func openSettings() {
        settings.show()
    }

    @objc private func toggleAI() {
        window?.makeKeyAndOrderFront(nil)
        canvas?.toggleAI()
    }

    /// The window title says what the AI is drawing.
    private func updateTitle() {
        guard let canvas = canvas else { return }
        if canvas.aiIsOn, canvas.aiTitle == "Autopilot" {
            window?.title = "KeyCanvas — Autopilot (the AI could not be reached)"
        } else if canvas.aiIsOn {
            window?.title = canvas.aiTitle.isEmpty ? "KeyCanvas — AI is composing…" : "KeyCanvas — AI: \(canvas.aiTitle)"
        } else {
            window?.title = "KeyCanvas"
        }
    }

    // MARK: - Window

    func windowDidEnterFullScreen(_ notification: Notification) {
        NSCursor.setHiddenUntilMouseMoves(true)
        window?.makeFirstResponder(canvas)
    }

    func windowDidExitFullScreen(_ notification: Notification) {
        window?.makeFirstResponder(canvas)
    }

    func windowWillClose(_ notification: Notification) {
        // Closing the canvas window quits the app, even if Settings is still open.
        if (notification.object as? NSWindow) === window {
            NSApp.terminate(nil)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationWillTerminate(_ notification: Notification) {
        canvas?.shutDown()
        if let token = awakeToken {
            ProcessInfo.processInfo.endActivity(token)
        }
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }
}
