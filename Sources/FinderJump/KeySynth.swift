import AppKit
import Carbon.HIToolbox

/// Synthesised keystrokes. Shared by PanelNavigator (which drives the panel)
/// and HotKeyManager (which re-posts the hotkey it swallowed).
enum KeySynth {

    /// A private source keeps our synthetic flags from being merged with
    /// whatever modifiers the user physically happens to be holding.
    private static let source = CGEventSource(stateID: .privateState)

    static func post(keyCode: CGKeyCode, flags: CGEventFlags = []) {
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) else {
            Log.error("could not create CGEvent for key \(keyCode)")
            return
        }
        down.flags = flags
        up.flags = flags
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    /// The hotkey is ⌃G, so Control is still physically down when we start.
    /// Posting ⌘⇧G on top of that would arrive as ⌃⌘⇧G, which is not the
    /// shortcut we want — wait for the user's fingers to come off first.
    @discardableResult
    static func waitForModifiersToClear(timeout: TimeInterval = 0.5) -> Bool {
        let watched: CGEventFlags = [.maskCommand, .maskShift, .maskControl, .maskAlternate]
        let deadline = Date().addingTimeInterval(timeout)

        repeat {
            let current = CGEventSource.flagsState(.combinedSessionState)
            if current.intersection(watched).isEmpty { return true }
            Thread.sleep(forTimeInterval: 0.01)
        } while Date() < deadline

        Log.info("modifiers still held after \(timeout)s — posting anyway")
        return false
    }
}
