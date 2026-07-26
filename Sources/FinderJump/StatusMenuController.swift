import AppKit

/// The menu bar item — the app's only persistent UI.
final class StatusMenuController: NSObject, NSMenuDelegate {

    private let statusItem: NSStatusItem
    private let statusLine = NSMenuItem(title: "Ready", action: nil, keyEquivalent: "")
    private let hotKeyLine = NSMenuItem(title: "Hotkey: —", action: nil, keyEquivalent: "")
    private let launchAtLoginItem = NSMenuItem(title: "Launch at Login", action: nil, keyEquivalent: "")
    private let autoFollowItem = NSMenuItem(title: "Follow Finder Automatically", action: nil, keyEquivalent: "")

    /// Called just before the menu is shown, so nothing on it is ever stale.
    var onMenuWillOpen: (() -> Void)?
    var onChangeHotKey: (() -> Void)?
    var onShowSetupGuide: (() -> Void)?
    var onAutoFollowChanged: (() -> Void)?
    var onHideIcon: (() -> Void)?

    override init() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()

        configureButton()
        let menu = buildMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    private func configureButton() {
        guard let button = statusItem.button else { return }

        if let image = NSImage(systemSymbolName: "arrow.right.to.line",
                               accessibilityDescription: "FinderJump") {
            image.isTemplate = true
            button.image = image
        } else {
            button.title = "FJ"
        }
        button.toolTip = "FinderJump \(Log.version)"
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()

        statusLine.isEnabled = false
        menu.addItem(statusLine)

        hotKeyLine.isEnabled = false
        menu.addItem(hotKeyLine)

        menu.addItem(item(title: "Change Hotkey…", action: #selector(changeHotKey)))

        menu.addItem(.separator())

        autoFollowItem.target = self
        autoFollowItem.action = #selector(toggleAutoFollow)
        autoFollowItem.toolTip = "When you change folders in Finder and return to an open dialog, "
            + "the dialog follows — no need to press the hotkey again."
        menu.addItem(autoFollowItem)

        launchAtLoginItem.target = self
        launchAtLoginItem.action = #selector(toggleLaunchAtLogin)
        menu.addItem(launchAtLoginItem)

        menu.addItem(item(title: "Hide Menu Bar Icon", action: #selector(hideIcon)))

        menu.addItem(.separator())

        menu.addItem(item(title: "Setup Guide…", action: #selector(showSetupGuide)))
        menu.addItem(item(title: "Open Accessibility Settings…", action: #selector(openAccessibilitySettings)))
        menu.addItem(item(title: "Open Automation Settings…", action: #selector(openAutomationSettings)))

        menu.addItem(.separator())

        let quit = NSMenuItem(title: "Quit FinderJump",
                              action: #selector(quit),
                              keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)

        return menu
    }

    private func item(title: String, action: Selector) -> NSMenuItem {
        let menuItem = NSMenuItem(title: title, action: action, keyEquivalent: "")
        menuItem.target = self
        return menuItem
    }

    // MARK: - State

    func setStatus(_ text: String) {
        statusLine.title = text
    }

    func setHotKeyDisplay(_ text: String) {
        hotKeyLine.title = "Hotkey: \(text)"
    }

    private func refreshToggles() {
        launchAtLoginItem.state = LaunchAtLogin.isEnabled ? .on : .off
        autoFollowItem.state = Settings.autoFollowEnabled ? .on : .off
    }

    func setIconVisible(_ visible: Bool) {
        statusItem.isVisible = visible
    }

    // MARK: - NSMenuDelegate

    func menuWillOpen(_ menu: NSMenu) {
        refreshToggles()
        onMenuWillOpen?()
    }

    // MARK: - Actions

    @objc private func changeHotKey() {
        onChangeHotKey?()
    }

    @objc private func showSetupGuide() {
        onShowSetupGuide?()
    }

    @objc private func toggleAutoFollow() {
        Settings.autoFollowEnabled.toggle()
        refreshToggles()
        onAutoFollowChanged?()
    }

    @objc private func hideIcon() {
        let alert = NSAlert()
        alert.messageText = "Hide the menu bar icon?"
        alert.informativeText = """
            FinderJump keeps running and the hotkey keeps working — there just \
            won't be anything to click.

            To get the icon back, open FinderJump.app again and choose \
            "Show Menu Bar Icon".
            """
        alert.addButton(withTitle: "Hide Icon")
        alert.addButton(withTitle: "Cancel")

        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        Settings.hideMenuBarIcon = true
        setIconVisible(false)
        Log.info("Menu bar icon hidden")
        onHideIcon?()
    }

    @objc private func toggleLaunchAtLogin() {
        let shouldEnable = !LaunchAtLogin.isEnabled
        if let error = LaunchAtLogin.setEnabled(shouldEnable) {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Could not \(shouldEnable ? "enable" : "disable") Launch at Login"
            alert.informativeText = error
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
        refreshToggles()
    }

    @objc private func openAccessibilitySettings() {
        PermissionsManager.openAccessibilitySettings()
    }

    @objc private func openAutomationSettings() {
        PermissionsManager.openAutomationSettings()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
