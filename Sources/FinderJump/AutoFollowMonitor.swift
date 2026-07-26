import AppKit

/// Keeps an already-open file dialog in sync with Finder.
///
/// The rule is deliberately narrow: when you leave an app that has a file
/// dialog focused, the current Finder folder is remembered. When you come back
/// to that same app and the dialog is still there, the dialog is re-navigated
/// **only if Finder's front window moved somewhere else while you were away.**
///
/// That last condition is what keeps this from being infuriating. Without it,
/// tabbing away from a dialog and back would yank it out of whatever folder you
/// had just navigated to by hand.
final class AutoFollowMonitor {

    /// Called with the folder to navigate to, and the process that owns the
    /// dialog. The caller does the actual navigation.
    var onFolderChanged: ((String, pid_t) -> Void)?

    private var dialogOwnerPID: pid_t?
    private var folderWhenLeft: String?
    private var lastFollow = Date.distantPast

    /// An app is not reliably frontmost the instant its activation notification
    /// arrives, and the synthesised keystrokes go wherever the front app is.
    private let settleDelay: TimeInterval = 0.2
    private let minimumInterval: TimeInterval = 0.5

    private var observers: [NSObjectProtocol] = []

    func start() {
        guard observers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter

        observers.append(center.addObserver(
            forName: NSWorkspace.didDeactivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            self?.appDeactivated(note)
        })

        observers.append(center.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            self?.appActivated(note)
        })
    }

    func stop() {
        let center = NSWorkspace.shared.notificationCenter
        observers.forEach(center.removeObserver(_:))
        observers.removeAll()
        forget()
    }

    private func forget() {
        dialogOwnerPID = nil
        folderWhenLeft = nil
    }

    // MARK: - Workspace notifications

    private func appDeactivated(_ note: Notification) {
        guard isArmed, let app = runningApp(from: note) else { return }

        guard PanelNavigator.hasFileDialog(pid: app.processIdentifier) else {
            // Left an app with no dialog — nothing to come back to.
            forget()
            return
        }

        dialogOwnerPID = app.processIdentifier
        folderWhenLeft = FinderQuery.frontWindowFolder()
        Log.info("Auto-follow armed for \(app.localizedName ?? "?") at \(folderWhenLeft ?? "no Finder window")")
    }

    private func appActivated(_ note: Notification) {
        guard isArmed,
              let app = runningApp(from: note),
              app.processIdentifier == dialogOwnerPID,
              let baseline = folderWhenLeft else { return }

        guard Date().timeIntervalSince(lastFollow) > minimumInterval else { return }

        guard let current = FinderQuery.frontWindowFolder() else {
            Log.info("Auto-follow: no Finder front window — leaving the dialog alone")
            return
        }
        guard current != baseline else { return }

        DispatchQueue.main.asyncAfter(deadline: .now() + settleDelay) { [weak self] in
            guard let self,
                  NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier,
                  PanelNavigator.hasFileDialog(pid: app.processIdentifier) else { return }

            self.lastFollow = Date()
            self.folderWhenLeft = current
            Log.info("Auto-follow: Finder moved \(baseline) → \(current)")
            self.onFolderChanged?(current, app.processIdentifier)
        }
    }

    private var isArmed: Bool {
        Settings.autoFollowEnabled && PermissionsManager.accessibilityState() == .granted
    }

    private func runningApp(from note: Notification) -> NSRunningApplication? {
        note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
    }
}
