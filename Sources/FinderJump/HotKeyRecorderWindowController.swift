import AppKit
import Carbon.HIToolbox

/// A one-shot "press the new shortcut" panel.
///
/// While it is open the global hotkey is unregistered, otherwise pressing the
/// current shortcut would just fire the hotkey instead of being recorded.
final class HotKeyRecorderWindowController: NSWindowController {

    private let promptLabel = NSTextField(labelWithString: "")
    private let hintLabel = NSTextField(labelWithString: "")
    private var monitor: Any?

    /// Called with the new binding once a valid combination is pressed.
    var onRecorded: ((HotKeyBinding) -> Void)?
    /// Called when the panel opens/closes so the caller can suspend the hotkey.
    var onRecordingStarted: (() -> Void)?
    var onRecordingEnded: (() -> Void)?

    convenience init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 380, height: 150),
                              styleMask: [.titled, .closable],
                              backing: .buffered,
                              defer: false)
        window.title = "Change Hotkey"
        window.isReleasedWhenClosed = false
        window.center()
        self.init(window: window)
        buildContent()
    }

    private func buildContent() {
        guard let contentView = window?.contentView else { return }

        promptLabel.stringValue = "Press the new shortcut…"
        promptLabel.font = .systemFont(ofSize: 22, weight: .medium)
        promptLabel.alignment = .center
        promptLabel.frame = NSRect(x: 20, y: 78, width: 340, height: 34)
        contentView.addSubview(promptLabel)

        hintLabel.stringValue = "Must include ⌃, ⌥ or ⌘.  Press ⎋ to cancel."
        hintLabel.font = .systemFont(ofSize: 11)
        hintLabel.textColor = .secondaryLabelColor
        hintLabel.alignment = .center
        hintLabel.frame = NSRect(x: 20, y: 40, width: 340, height: 20)
        contentView.addSubview(hintLabel)
    }

    func present() {
        onRecordingStarted?()
        startMonitoring()

        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        window?.delegate = self
    }

    private func startMonitoring() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            self?.handle(event) == true ? nil : event
        }
    }

    private func stopMonitoring() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }

    /// Returns true when the event was consumed.
    private func handle(_ event: NSEvent) -> Bool {
        if event.keyCode == UInt16(kVK_Escape) {
            close()
            return true
        }

        let carbonModifiers = Self.carbonModifiers(from: event.modifierFlags)
        let requiresOneOf = UInt32(controlKey) | UInt32(optionKey) | UInt32(cmdKey)

        guard carbonModifiers & requiresOneOf != 0 else {
            // Shift alone would shadow ordinary typing everywhere.
            promptLabel.stringValue = "Needs ⌃, ⌥ or ⌘"
            promptLabel.textColor = .systemRed
            return true
        }

        let binding = HotKeyBinding(keyCode: UInt32(event.keyCode),
                                    carbonModifiers: carbonModifiers)
        promptLabel.textColor = .labelColor
        promptLabel.stringValue = binding.displayString

        onRecorded?(binding)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            self?.close()
        }
        return true
    }

    private static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var modifiers: UInt32 = 0
        if flags.contains(.control) { modifiers |= UInt32(controlKey) }
        if flags.contains(.option)  { modifiers |= UInt32(optionKey) }
        if flags.contains(.shift)   { modifiers |= UInt32(shiftKey) }
        if flags.contains(.command) { modifiers |= UInt32(cmdKey) }
        return modifiers
    }
}

extension HotKeyRecorderWindowController: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        stopMonitoring()
        promptLabel.stringValue = "Press the new shortcut…"
        promptLabel.textColor = .labelColor
        onRecordingEnded?()
    }
}
