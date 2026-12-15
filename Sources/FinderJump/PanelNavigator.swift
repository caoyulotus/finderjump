import AppKit
import ApplicationServices
import Carbon.HIToolbox

enum NavigationOutcome {
    case navigated(strategy: String)
    /// The frontmost window is not an open/save panel. Caller should do nothing
    /// visible and let the keystroke through.
    case noFileDialog
    case failed(String)
}

/// Points a frontmost NSOpenPanel/NSSavePanel at a folder.
///
/// Every identifier below was read off live panels with an accessibility tree
/// dump — TextEdit (save), Preview (open), VS Code and Claude (open, Electron).
/// See the note on each constant. None of it is guesswork.
enum PanelNavigator {

    // MARK: - Identifiers observed in Phase 3

    /// The panel itself. Verified on TextEdit (save), Preview (open) and
    /// VS Code (open). Deliberately the *only* thing we match on: AXRole is
    /// AXSheet when the panel hangs off a document window and AXWindow when it
    /// stands alone, so role is not a reliable signal.
    private static let panelIdentifiers: Set<String> = ["open-panel", "save-panel"]

    /// The "Go to Folder" sheet. Identical across all three apps probed —
    /// unsurprising, since every app shares one panel service process.
    private static let goToSheetIdentifier = "GoToWindow"

    /// Direct child of the sheet; no tree walking needed.
    private static let pathFieldIdentifier = "PathTextField"

    // MARK: - Timing

    private static let pollInterval: TimeInterval = 0.008
    private static let sheetAppearTimeout: TimeInterval = 2.0
    private static let sheetDismissTimeout: TimeInterval = 1.0
    private static let axMessagingTimeout: Float = 1.0
    private static let pasteboardRestoreDelay: TimeInterval = 1.0

    // MARK: - Entry point

    /// Cheap pre-check so the caller can bail out before bothering Finder.
    static var isFileDialogFrontmost: Bool {
        focusedFileDialog() != nil
    }

    /// Same check against a specific process, for callers reacting to app
    /// activation rather than to the hotkey.
    static func hasFileDialog(pid: pid_t) -> Bool {
        guard let app = NSRunningApplication(processIdentifier: pid) else { return false }
        return focusedFileDialog(in: app) != nil
    }

    static func navigate(to path: String, expectedWindow: AXUIElement? = nil) -> NavigationOutcome {
        guard let dialog = focusedFileDialog(),
              expectedWindow.map({ CFEqual($0, dialog.window) }) ?? true else {
            return .noFileDialog
        }
        Log.info("File dialog detected: \(dialog.identifier) in \(dialog.appName)")

        // The user is still holding ⌃ from the hotkey; anything we post now
        // would pick that modifier up.
        KeySynth.waitForModifiersToClear()

        // Both strategies use the same system sheet. Reuse it for the
        // fallback so the dialog does not animate closed and open again.
        KeySynth.post(keyCode: CGKeyCode(kVK_ANSI_G), flags: [.maskCommand, .maskShift])
        guard let sheet = waitForGoToSheet(in: dialog.appElement) else {
            return .failed("Go to Folder sheet did not open")
        }

        let forceB = UserDefaults.standard.bool(forKey: "forceStrategyB")
        if !forceB, strategyA(sheet: sheet, dialog: dialog, path: path) {
            return .navigated(strategy: "A (direct AXValue)")
        }

        if strategyB(dialog: dialog, path: path) {
            return .navigated(strategy: "B (pasteboard)")
        }
        // Only dismiss our sheet if the original app still has it focused.
        if NSWorkspace.shared.frontmostApplication?.processIdentifier == dialog.pid,
           goToSheet(in: dialog.appElement) != nil {
            KeySynth.post(keyCode: CGKeyCode(kVK_Escape))
        }
        return .failed("both strategies failed")
    }

    // MARK: - Detection

    static func frontmostDialogGeometry() -> (window: AXUIElement, frame: CGRect)? {
        guard let window = focusedFileDialog()?.window,
              let position = value(window, kAXPositionAttribute),
              CFGetTypeID(position as CFTypeRef) == AXValueGetTypeID(),
              let size = value(window, kAXSizeAttribute),
              CFGetTypeID(size as CFTypeRef) == AXValueGetTypeID(),
              let primaryScreen = NSScreen.screens.first else { return nil }

        var origin = CGPoint.zero
        var dimensions = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &origin),
              AXValueGetValue(size as! AXValue, .cgSize, &dimensions),
              dimensions.width > 0, dimensions.height > 0 else { return nil }

        // Accessibility measures Y down from the primary display's top edge.
        let frame = CGRect(x: origin.x, y: primaryScreen.frame.maxY - origin.y - dimensions.height,
                           width: dimensions.width, height: dimensions.height)
        return (window, frame)
    }

    private struct FileDialog {
        let window: AXUIElement
        let pid: pid_t
        let appName: String
        let appElement: AXUIElement
        let identifier: String
    }

    private static func focusedFileDialog(in explicitApp: NSRunningApplication? = nil) -> FileDialog? {
        guard let app = explicitApp ?? NSWorkspace.shared.frontmostApplication else { return nil }

        // NSOpenPanel/NSSavePanel are rendered out of process, but they appear
        // in the *host* app's accessibility tree — never target the XPC service.
        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(appElement, axMessagingTimeout)

        // Must come from kAXFocusedWindow: when the panel is a sheet it does not
        // appear in kAXWindows at all (that lists the document window instead).
        guard let focused = element(appElement, kAXFocusedWindowAttribute),
              let identifier = string(focused, kAXIdentifierAttribute),
              panelIdentifiers.contains(identifier) else {
            return nil
        }

        return FileDialog(window: focused,
                          pid: app.processIdentifier,
                          appName: app.localizedName ?? "?",
                          appElement: appElement,
                          identifier: identifier)
    }

    // MARK: - Strategy A — set the text field directly

    private static func strategyA(sheet: AXUIElement, dialog: FileDialog, path: String) -> Bool {
        guard let field = poll(timeout: 0.08, {
            child(of: sheet, withIdentifier: pathFieldIdentifier)
        }) else {
            Log.error("Strategy A: \(pathFieldIdentifier) not found in the sheet")
            return false
        }

        // The field always arrives with the previously typed path still in it,
        // so this has to replace rather than append — setting AXValue does.
        let status = AXUIElementSetAttributeValue(field,
                                                  kAXValueAttribute as CFString,
                                                  path as CFTypeRef)
        guard status == .success else {
            Log.error("Strategy A: setting AXValue failed (AXError \(status.rawValue))")
            return false
        }

        KeySynth.post(keyCode: CGKeyCode(kVK_Return))

        guard waitForGoToSheetToClose(in: dialog.appElement) else {
            Log.error("Strategy A: sheet stayed open after Return")
            return false
        }
        return true
    }

    // MARK: - Strategy B — pasteboard round trip

    private static func strategyB(dialog: FileDialog, path: String) -> Bool {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == dialog.pid,
              goToSheet(in: dialog.appElement) != nil else { return false }
        let pasteboard = NSPasteboard.general
        let saved = snapshotPasteboard(pasteboard)

        pasteboard.clearContents()
        pasteboard.setString(path, forType: .string)

        let jumpChangeCount = pasteboard.changeCount
        defer {
            // Give the paste time to land before handing the pasteboard back.
            DispatchQueue.main.asyncAfter(deadline: .now() + pasteboardRestoreDelay) {
                guard pasteboard.changeCount == jumpChangeCount else { return }
                restorePasteboard(saved, to: pasteboard)
            }
        }

        // Select first — the field holds the previous path, and paste alone
        // would only replace whatever happens to be selected.
        KeySynth.post(keyCode: CGKeyCode(kVK_ANSI_A), flags: [.maskCommand])
        KeySynth.post(keyCode: CGKeyCode(kVK_ANSI_V), flags: [.maskCommand])
        Thread.sleep(forTimeInterval: 0.08)
        KeySynth.post(keyCode: CGKeyCode(kVK_Return))

        let succeeded = waitForGoToSheetToClose(in: dialog.appElement)
        if !succeeded {
            Log.error("Strategy B: sheet stayed open after Return")
        }
        return succeeded
    }

    private static func snapshotPasteboard(_ pasteboard: NSPasteboard) -> [NSPasteboardItem] {
        // NSPasteboardItem instances go stale the moment clearContents() runs,
        // so every representation has to be copied out now.
        guard let items = pasteboard.pasteboardItems else { return [] }
        return items.map { item in
            let copy = NSPasteboardItem()
            for type in item.types {
                if let data = item.data(forType: type) {
                    copy.setData(data, forType: type)
                }
            }
            return copy
        }
    }

    private static func restorePasteboard(_ items: [NSPasteboardItem], to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        if !items.isEmpty {
            pasteboard.writeObjects(items)
        }
        Log.info("Pasteboard restored (\(items.count) item(s))")
    }

    // MARK: - Waiting (polled, never a fixed sleep)

    private static func goToSheet(in appElement: AXUIElement) -> AXUIElement? {
        guard let focused = element(appElement, kAXFocusedWindowAttribute),
              string(focused, kAXIdentifierAttribute) == goToSheetIdentifier else { return nil }
        return focused
    }

    private static func waitForGoToSheet(in appElement: AXUIElement) -> AXUIElement? {
        poll(timeout: sheetAppearTimeout) { goToSheet(in: appElement) }
    }

    private static func waitForGoToSheetToClose(in appElement: AXUIElement) -> Bool {
        poll(timeout: sheetDismissTimeout) { () -> Bool? in
            let focused = element(appElement, kAXFocusedWindowAttribute)
            let identifier = focused.flatMap { string($0, kAXIdentifierAttribute) }
            return identifier == goToSheetIdentifier ? nil : true
        } ?? false
    }

    private static func poll<T>(timeout: TimeInterval, _ probe: () -> T?) -> T? {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if let result = probe() { return result }
            Thread.sleep(forTimeInterval: pollInterval)
        } while Date() < deadline
        return nil
    }

    // MARK: - AX accessors

    private static func child(of element: AXUIElement, withIdentifier identifier: String) -> AXUIElement? {
        let children = (value(element, kAXChildrenAttribute) as? [AXUIElement]) ?? []
        return children.first { string($0, kAXIdentifierAttribute) == identifier }
    }

    private static func value(_ element: AXUIElement, _ attribute: String) -> Any? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &result) == .success else {
            return nil
        }
        return result
    }

    private static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        value(element, attribute) as? String
    }

    private static func element(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
        guard let raw = value(element, attribute),
              CFGetTypeID(raw as CFTypeRef) == AXUIElementGetTypeID() else { return nil }
        return (raw as! AXUIElement)
    }
}
