import AppKit

// ─────────────────────────────────────────────────────────────────────────────
//  SelfTest.swift — a developer check. It only runs when the app is started
//  with the KEYCANVAS_SELFTEST setting, never in normal use. It presses a few
//  keys, resizes the window, optionally starts AI drawing and full screen,
//  saves pictures of the canvas into a folder, and quits.
// ─────────────────────────────────────────────────────────────────────────────

final class SelfTest {
    private let folder: URL
    private let window: NSWindow
    private let canvas: CanvasView
    private let env = ProcessInfo.processInfo.environment
    private var clock: Double = 0

    init(folder: String, window: NSWindow, canvas: CanvasView) {
        self.folder = URL(fileURLWithPath: folder)
        self.window = window
        self.canvas = canvas
    }

    private func log(_ text: String) {
        let line = text + "\n"
        let file = folder.appendingPathComponent("log.txt")
        if let handle = try? FileHandle(forWritingTo: file) {
            handle.seekToEndOfFile()
            handle.write(line.data(using: .utf8) ?? Data())
            try? handle.close()
        } else {
            try? line.data(using: .utf8)?.write(to: file)
        }
    }

    private func state(_ label: String) {
        let full = window.styleMask.contains(.fullScreen)
        log("\(label): window \(Int(window.frame.width))x\(Int(window.frame.height)) canvas \(Int(canvas.bounds.width))x\(Int(canvas.bounds.height)) fullScreen=\(full) resizable=\(window.styleMask.contains(.resizable)) screen=\(window.screen?.localizedName ?? "?") ai=\(canvas.aiIsOn) title=\(canvas.aiTitle) windowTitle=\(window.title) windowNumber=\(window.windowNumber) active=\(NSApp.isActive) key=\(window.isKeyWindow) visible=\(window.isVisible) onActiveSpace=\(window.isOnActiveSpace) menu=\(canvas.menuIsShowing) moving=\(canvas.shapeIsMoving)")
    }

    private func picture(_ name: String) {
        if let data = canvas.debugPNG() {
            try? data.write(to: folder.appendingPathComponent(name))
        }
    }

    private func after(_ seconds: Double, _ work: @escaping () -> Void) {
        clock += seconds
        DispatchQueue.main.asyncAfter(deadline: .now() + clock, execute: work)
    }

    private func press(_ code: UInt16, shift: Bool = false) {
        canvas.handleKey(code: code, character: "", command: false, shift: shift, isRepeat: false, now: CACurrentMediaTime())
    }

    func run() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if env["KEYCANVAS_SELFTEST_SETTINGS"] == "1" {
            // Opens Settings, types a direction, presses "Save and test", and writes down what the window says.
            func settingsWindow() -> NSWindow? { NSApp.windows.first { $0.title == "KeyCanvas Settings" } }
            func texts() -> String {
                let views = settingsWindow()?.contentView?.subviews ?? []
                return views.compactMap { ($0 as? NSTextField)?.stringValue }.filter { !$0.isEmpty }.joined(separator: " | ")
            }
            after(1.0) {
                if AppSettings.shared.order.isEmpty {
                    self.canvas.toggleAI()              // with no key saved this opens Settings
                } else {
                    _ = (NSApp.delegate as? NSObject)?.perform(Selector(("openSettings")))
                }
            }
            after(1.0) { self.log("settings windowNumber=\(settingsWindow()?.windowNumber ?? -1) aiOn=\(self.canvas.aiIsOn)"); self.log("texts: " + texts()) }
            after(2.5) {
                let buttons = (settingsWindow()?.contentView?.subviews ?? []).compactMap { $0 as? NSButton }
                buttons.first { $0.title == "Save and test" }?.performClick(nil)
            }
            after(6.0) { self.log("settings tested"); self.log("texts: " + texts()) }
            after(2.5) { self.state("end"); NSApp.terminate(nil) }
            return
        }
        if env["KEYCANVAS_SELFTEST_ROWS"] == "1" {
            // Every key of one column in turn (the four versions of one motion), then Esc back to the menu.
            let columns: [[UInt16]] = [[23, 17, 5, 11], [26, 32, 38, 46], [28, 34, 40, 43]]   // 5 T G B, 7 U J M, 8 I K ,
            for (c, column) in columns.enumerated() {
                for (r, code) in column.enumerated() {
                    after(0.4) { self.press(code) }
                    after(4.0) { self.picture("rows-\(c)-\(r).png") }
                }
            }
            after(0.3) { self.state("before esc") ; self.press(53) }
            after(0.8) { self.picture("esc-menu.png"); self.state("after esc") }
            after(0.3) { self.press(12) }                                               // Q: a key starts drawing again
            after(0.6) { self.state("after Q") }
            after(0.3) { self.state("end"); NSApp.terminate(nil) }
            return
        }
        if env["KEYCANVAS_SELFTEST_GUIDE"] == "1" {
            // Pictures of the start screen at three window sizes.
            after(1.0) { self.picture("guide-default.png"); self.state("guide default") }
            after(0.2) { self.window.setContentSize(Config.windowMinSize) }
            after(1.0) { self.picture("guide-smallest.png"); self.state("guide smallest") }
            after(0.2) { self.window.setContentSize(NSSize(width: 700, height: 900)) }
            after(1.0) { self.picture("guide-tall.png"); self.state("guide tall") }
            after(0.2) { self.window.setContentSize(Config.windowSize) }
            after(0.5) { self.state("end"); NSApp.terminate(nil) }
            return
        }
        after(1.0) { self.state("start"); self.press(17) }                          // T: small spiral
        after(2.5) { self.press(18, shift: true) }                                  // Shift+1: add a dot line
        after(2.0) { self.picture("1-window.png"); self.state("drawing") }
        after(0.2) { self.window.setContentSize(NSSize(width: 760, height: 520)) }
        after(1.5) { self.picture("2-smaller.png"); self.state("smaller") }
        after(0.2) { self.window.setContentSize(NSSize(width: 1240, height: 780)) }
        after(1.5) { self.picture("3-larger.png"); self.state("larger") }

        if env["KEYCANVAS_SELFTEST_AI"] == "1" {
            let seconds = Double(env["KEYCANVAS_SELFTEST_AI_SECONDS"] ?? "") ?? 14
            after(0.3) { self.canvas.toggleAI(); self.state("ai asked") }
            after(seconds * 0.5) { self.picture("4-ai-early.png"); self.state("ai early") }
            after(seconds * 0.5) { self.picture("5-ai-later.png"); self.state("ai later") }
            after(0.2) { self.press(5) ; self.state("after pressing G") }           // a shape key takes over
        }
        if env["KEYCANVAS_SELFTEST_FULLSCREEN"] == "1" {
            after(0.5) { self.state("before full screen"); self.window.toggleFullScreen(nil) }
            after(4.0) { self.picture("6-fullscreen.png"); self.state("full screen") }
            after(0.3) { self.press(53) }                                           // Esc
            after(0.15) { self.press(53) }                                          // Esc again: leaves full screen
            after(3.0) { self.picture("7-window-again.png"); self.state("window again") }
        }
        after(0.5) { self.state("end"); NSApp.terminate(nil) }
    }
}
