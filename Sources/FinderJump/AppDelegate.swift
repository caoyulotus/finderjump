import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {

    private var statusMenu: StatusMenuController?
    private let hotKeyManager = HotKeyManager()
    private let autoFollow = AutoFollowMonitor()
    private let folderPanel = FolderJumpPanel()

    private lazy var onboarding = OnboardingWindowController()
    private lazy var recorder = HotKeyRecorderWindowController()

    private static let hasCompletedOnboardingKey = "hasCompletedOnboarding"

    func applicationDidFinishLaunching(_ notification: Notification) {
        // LSUIElement in Info.plist already does this for the bundled app; setting
        // it here keeps `swift run` (unbundled) from bouncing into the Dock.
        NSApp.setActivationPolicy(.accessory)
        Log.info("FinderJump \(Log.version) starting")

        let menu = StatusMenuController()
        menu.onMenuWillOpen = { [weak self] in self?.refreshStatus() }
        menu.onChangeHotKey = { [weak self] in self?.presentRecorder() }
        menu.onShowSetupGuide = { [weak self] in self?.onboarding.present() }
        menu.onFolderPanelChanged = { [weak self] in self?.syncFolderPanel() }
        menu.onAutoFollowChanged = { [weak self] in self?.syncAutoFollow() }
        menu.onHideIcon = { Log.info("Running with no menu bar icon") }
        menu.setIconVisible(!Settings.hideMenuBarIcon)
        statusMenu = menu

        autoFollow.onFolderChanged = { [weak self] path, pid in
            self?.followFinder(to: path, pid: pid)
        }
        syncAutoFollow()
        syncFolderPanel()

        hotKeyManager.onPress = { [weak self] in self?.handleHotKey() }
        hotKeyManager.register()
        menu.setHotKeyDisplay(hotKeyManager.binding.displayString)

        configureRecorder()
        showOnboardingOnFirstLaunch()
        refreshStatus()

        // Walking to System Settings and back should update the UI without a
        // relaunch; an accessory app becomes active when its windows come up.
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(applicationRegainedFocus),
                                               name: NSApplication.didBecomeActiveNotification,
                                               object: nil)
    }

    private func syncFolderPanel() {
        if Settings.folderPanelEnabled {
            folderPanel.start()
            Log.info("Folder panel enabled")
        } else {
            folderPanel.stop()
            Log.info("Folder panel disabled")
        }
    }

    // MARK: - Auto-follow

    private func syncAutoFollow() {
        if Settings.autoFollowEnabled {
            autoFollow.start()
            Log.info("Auto-follow enabled")
        } else {
            autoFollow.stop()
            Log.info("Auto-follow disabled")
        }
    }

    private func followFinder(to path: String, pid: pid_t) {
        switch PanelNavigator.navigate(to: path) {
        case .navigated(let strategy):
            Log.info("Auto-follow navigated via strategy \(strategy)")
        case .noFileDialog:
            Log.info("Auto-follow: dialog vanished before navigating")
        case .failed(let message):
            // Deliberately silent: the user did not press anything, so a beep
            // here would be noise they cannot connect to any action.
            Log.error("Auto-follow navigation failed: \(message)")
        }
    }

    // MARK: - Menu bar icon

    /// Launching the app again while the icon is hidden is the escape hatch.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        guard Settings.hideMenuBarIcon else { return true }

        let alert = NSAlert()
        alert.messageText = "FinderJump 已在运行"
        alert.informativeText = "菜单栏图标已隐藏。快捷键"
            + "（\(hotKeyManager.binding.displayString)）仍可使用。"
        alert.addButton(withTitle: "显示菜单栏图标")
        alert.addButton(withTitle: "继续隐藏")
        alert.addButton(withTitle: "退出 FinderJump")

        NSApp.activate(ignoringOtherApps: true)
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            Settings.hideMenuBarIcon = false
            statusMenu?.setIconVisible(true)
            Log.info("Menu bar icon restored")
        case .alertThirdButtonReturn:
            NSApp.terminate(nil)
        default:
            break
        }
        return true
    }

    // MARK: - Onboarding

    private func showOnboardingOnFirstLaunch() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: Self.hasCompletedOnboardingKey) else { return }
        defaults.set(true, forKey: Self.hasCompletedOnboardingKey)

        // Ask for Accessibility up front so the app lands in the system list;
        // the guide explains what the prompt is for.
        _ = PermissionsManager.accessibilityState(prompt: true)
        onboarding.present()
    }

    @objc private func applicationRegainedFocus() {
        refreshStatus()
        if onboarding.window?.isVisible == true {
            onboarding.refresh()
        }
    }

    // MARK: - Hotkey recorder

    private func configureRecorder() {
        // Suspend the hotkey while recording, or pressing the current shortcut
        // would fire it instead of being captured.
        recorder.onRecordingStarted = { [weak self] in self?.hotKeyManager.unregister() }
        recorder.onRecordingEnded = { [weak self] in self?.hotKeyManager.register(logging: false) }
        recorder.onRecorded = { [weak self] binding in
            guard let self else { return }
            if self.hotKeyManager.update(to: binding) {
                self.statusMenu?.setHotKeyDisplay(binding.displayString)
                Log.info("Hotkey changed to \(binding.displayString)")
            } else {
                self.showHotKeyTakenAlert(binding)
            }
        }
    }

    private func presentRecorder() {
        recorder.present()
    }

    private func showHotKeyTakenAlert(_ binding: HotKeyBinding) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "无法使用 \(binding.displayString)"
        alert.informativeText = "该快捷键已被其他应用占用。"
            + "仍使用原快捷键 \(hotKeyManager.binding.displayString)。"
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    // MARK: - Permissions

    @objc private func refreshStatus() {
        let accessibility = PermissionsManager.accessibilityState()
        let automation = PermissionsManager.automationState()

        let text: String
        switch (accessibility, automation) {
        case (.granted, .granted):
            text = "就绪"
        case (.granted, .targetNotRunning):
            text = "就绪 (Finder not running)"
        case (.denied, _), (.undetermined, _):
            text = "需要辅助功能权限"
        case (_, .denied):
            text = "需要自动化权限"
        case (_, .undetermined):
            text = "尚未授予自动化权限"
        default:
            text = "就绪"
        }

        statusMenu?.setStatus(text)
        Log.info("Status: \(text)  [accessibility=\(accessibility) automation=\(automation)]")
    }

    // MARK: - Hotkey

    private func handleHotKey() {
        Log.info("Hotkey pressed (\(hotKeyManager.binding.displayString))")

        guard PermissionsManager.accessibilityState() == .granted else {
            Log.error("Accessibility is not granted — cannot inspect the frontmost window")
            refreshStatus()
            PermissionsManager.showAccessibilityDeniedAlert()
            return
        }

        // Check for the panel *before* asking Finder anything. The spec lists the
        // Finder query first, but doing it in that order means pressing ⌃G in an
        // ordinary text field would beep whenever Finder is closed — for a
        // shortcut that is supposed to be an invisible no-op outside dialogs.
        guard PanelNavigator.isFileDialogFrontmost else {
            Log.info("No file dialog frontmost — re-posting the keystroke")
            hotKeyManager.repostToFrontmostApp()
            return
        }

        let path: String
        switch FinderQuery.resolveFolder() {
        case .success(let result):
            Log.info("Finder folder → \(result.path)  [via \(result.source.rawValue)]")
            path = result.path

        case .failure(.finderNotRunning):
            Log.error("Finder is not running — aborting")
            NSSound.beep()
            return

        case .failure(.automationDenied):
            Log.error("Apple Events to Finder are blocked by TCC")
            refreshStatus()
            PermissionsManager.showAutomationDeniedAlert()
            return

        case .failure(.scriptFailed(let message)):
            Log.error("Could not resolve a folder: \(message)")
            NSSound.beep()
            return
        }

        let started = Date()
        switch PanelNavigator.navigate(to: path) {
        case .navigated(let strategy):
            let elapsed = Int(Date().timeIntervalSince(started) * 1000)
            Log.info("Navigated via strategy \(strategy) in \(elapsed)ms")

        case .noFileDialog:
            // Raced: the panel closed between the pre-check and the navigation.
            Log.info("File dialog vanished before navigating — doing nothing")

        case .failed(let message):
            Log.error("Navigation failed: \(message)")
            NSSound.beep()
        }
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }
}
