import AppKit
import ApplicationServices

/// The two TCC grants FinderJump cannot work without.
enum PermissionState: Equatable {
    case granted
    case denied
    /// Never asked yet — the prompt will appear on first real use.
    case undetermined
    /// Only meaningful for Automation: the target app isn't running.
    case targetNotRunning
}

enum PermissionsManager {

    static let finderBundleID = "com.apple.finder"

    // MARK: - Accessibility

    /// Passing `prompt: true` shows the system "grant access" dialog. Only do
    /// that on an explicit user action or first launch — it nags otherwise.
    static func accessibilityState(prompt: Bool = false) -> PermissionState {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [key: prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(options) ? .granted : .denied
    }

    // MARK: - Automation (Apple Events → Finder)

    /// Uses AEDeterminePermissionToAutomateTarget so we can read the state
    /// without actually sending an event and tripping an error dialog.
    static func automationState(promptIfNeeded: Bool = false) -> PermissionState {
        guard isFinderRunning else { return .targetNotRunning }

        var target = AEAddressDesc()
        var bundleIDBytes = Array(finderBundleID.utf8)
        let createStatus = AECreateDesc(typeApplicationBundleID,
                                        &bundleIDBytes,
                                        bundleIDBytes.count,
                                        &target)
        guard createStatus == noErr else { return .undetermined }
        defer { AEDisposeDesc(&target) }

        let status = AEDeterminePermissionToAutomateTarget(&target,
                                                          typeWildCard,
                                                          typeWildCard,
                                                          promptIfNeeded)
        switch status {
        case noErr:
            return .granted
        case OSStatus(errAEEventNotPermitted):
            return .denied
        case OSStatus(errAEEventWouldRequireUserConsent):
            return .undetermined
        case OSStatus(procNotFound):
            return .targetNotRunning
        default:
            Log.error("AEDeterminePermissionToAutomateTarget returned \(status)")
            return .undetermined
        }
    }

    static var isFinderRunning: Bool {
        !NSRunningApplication
            .runningApplications(withBundleIdentifier: finderBundleID)
            .isEmpty
    }

    // MARK: - Settings deep links

    static func openAccessibilitySettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    }

    static func openAutomationSettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")
    }

    private static func open(_ urlString: String) {
        guard let url = URL(string: urlString) else { return }
        NSWorkspace.shared.open(url)
    }

    // MARK: - Alerts

    static func showAutomationDeniedAlert() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "FinderJump needs permission to control Finder"
        alert.informativeText = """
            FinderJump asks Finder which folder its front window is showing. \
            macOS is currently blocking that.

            Open Privacy & Security → Automation, find FinderJump, and turn on Finder.
            """
        alert.addButton(withTitle: "Open Automation Settings…")
        alert.addButton(withTitle: "Later")

        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            openAutomationSettings()
        }
    }

    static func showAccessibilityDeniedAlert() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "FinderJump needs Accessibility access"
        alert.informativeText = """
            FinderJump reads the frontmost window to find an open or save dialog, \
            and types into it. That requires Accessibility access.

            Open Privacy & Security → Accessibility and turn on FinderJump.
            """
        alert.addButton(withTitle: "Open Accessibility Settings…")
        alert.addButton(withTitle: "Later")

        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            openAccessibilitySettings()
        }
    }
}
