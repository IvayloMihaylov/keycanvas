import AppKit

// ─────────────────────────────────────────────────────────────────────────────
//  main.swift — program entry point. No storyboard; the menus are built in code.
// ─────────────────────────────────────────────────────────────────────────────

let app = NSApplication.shared
let appDelegate = AppDelegate()
app.delegate = appDelegate
app.setActivationPolicy(.regular)
app.run()
