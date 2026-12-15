import AppKit

/// The menu bar item — the app's only persistent UI.
final class StatusMenuController: NSObject, NSMenuDelegate {

    private let statusItem: NSStatusItem
    private let statusLine = NSMenuItem(title: "就绪", action: nil, keyEquivalent: "")
    private let hotKeyLine = NSMenuItem(title: "快捷键：—", action: nil, keyEquivalent: "")
    private let launchAtLoginItem = NSMenuItem(title: "登录时启动", action: nil, keyEquivalent: "")
    private let folderPanelItem = NSMenuItem(title: "显示跳转浮窗", action: nil, keyEquivalent: "")
    private let autoFollowItem = NSMenuItem(title: "自动跟随 Finder", action: nil, keyEquivalent: "")

    /// Called just before the menu is shown, so nothing on it is ever stale.
    var onMenuWillOpen: (() -> Void)?
    var onChangeHotKey: (() -> Void)?
    var onShowSetupGuide: (() -> Void)?
    var onFolderPanelChanged: (() -> Void)?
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

        menu.addItem(item(title: "更改快捷键…", action: #selector(changeHotKey)))

        menu.addItem(.separator())

        folderPanelItem.target = self
        folderPanelItem.action = #selector(toggleFolderPanel)
        menu.addItem(folderPanelItem)

        autoFollowItem.target = self
        autoFollowItem.action = #selector(toggleAutoFollow)
        autoFollowItem.toolTip = "在 Finder 切换目录后返回文件对话框，"
            + "对话框会自动跳转到新目录。"
        menu.addItem(autoFollowItem)

        launchAtLoginItem.target = self
        launchAtLoginItem.action = #selector(toggleLaunchAtLogin)
        menu.addItem(launchAtLoginItem)

        menu.addItem(item(title: "隐藏菜单栏图标", action: #selector(hideIcon)))

        menu.addItem(.separator())

        menu.addItem(item(title: "设置指南…", action: #selector(showSetupGuide)))
        menu.addItem(item(title: "打开辅助功能设置…", action: #selector(openAccessibilitySettings)))
        menu.addItem(item(title: "打开自动化设置…", action: #selector(openAutomationSettings)))

        menu.addItem(.separator())

        let quit = NSMenuItem(title: "退出 FinderJump",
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
        hotKeyLine.title = "快捷键：\(text)"
    }

    private func refreshToggles() {
        folderPanelItem.state = Settings.folderPanelEnabled ? .on : .off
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

    @objc private func toggleFolderPanel() {
        Settings.folderPanelEnabled.toggle()
        refreshToggles()
        onFolderPanelChanged?()
    }

    @objc private func toggleAutoFollow() {
        Settings.autoFollowEnabled.toggle()
        refreshToggles()
        onAutoFollowChanged?()
    }

    @objc private func hideIcon() {
        let alert = NSAlert()
        alert.messageText = "隐藏菜单栏图标？"
        alert.informativeText = """
            隐藏后 FinderJump 会继续运行，快捷键仍可使用。重新打开 FinderJump 并选择「显示菜单栏图标」即可恢复。
            """
        alert.addButton(withTitle: "隐藏图标")
        alert.addButton(withTitle: "取消")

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
            alert.messageText = "无法\(shouldEnable ? "开启" : "关闭")登录时启动"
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
