import AppKit

// Entry point. Deliberately NOT using @main so that this stays a plain
// top-level main.swift — simplest thing that works with SwiftPM executables.

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
