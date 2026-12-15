import AppKit

/// First-launch explainer for the two TCC grants FinderJump needs.
/// Re-checks whenever the app regains focus, so walking to System Settings and
/// back updates it without a relaunch.
final class OnboardingWindowController: NSWindowController {

    private let accessibilityStatus = NSTextField(labelWithString: "")
    private let automationStatus = NSTextField(labelWithString: "")
    private let summaryLabel = NSTextField(labelWithString: "")

    convenience init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 396),
                              styleMask: [.titled, .closable],
                              backing: .buffered,
                              defer: false)
        window.title = "FinderJump 设置"
        window.isReleasedWhenClosed = false
        window.center()
        self.init(window: window)
        buildContent()
    }

    func present() {
        refresh()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    // MARK: - Content

    private func buildContent() {
        guard let contentView = window?.contentView else { return }

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 22)
        ])

        let title = NSTextField(labelWithString: "FinderJump 需要两项权限")
        title.font = .systemFont(ofSize: 17, weight: .semibold)
        stack.addArrangedSubview(title)

        let intro = wrappingLabel(
            "在「打开」或「保存」对话框中，按快捷键或点「跳转」，"
            + "即可前往 Finder 当前目录。"
            + "macOS 会分别请求以下两项权限。"
        )
        stack.addArrangedSubview(intro)

        stack.addArrangedSubview(separator())

        stack.addArrangedSubview(sectionTitle("1. 辅助功能"))
        stack.addArrangedSubview(wrappingLabel(
            "允许 FinderJump 识别当前的文件对话框，"
            + "并将目录路径输入其中。"
        ))
        stack.addArrangedSubview(row(status: accessibilityStatus,
                                     buttonTitle: "打开辅助功能设置…",
                                     action: #selector(openAccessibility)))

        stack.addArrangedSubview(separator())

        stack.addArrangedSubview(sectionTitle("2. 自动化 → Finder"))
        stack.addArrangedSubview(wrappingLabel(
            "允许 FinderJump 读取 Finder 当前窗口的文件夹。"
            + "首次按快捷键或点击「授权」时，macOS 会询问是否允许。"
        ))
        stack.addArrangedSubview(row(status: automationStatus,
                                     buttonTitle: "打开自动化设置…",
                                     action: #selector(openAutomation)))

        stack.addArrangedSubview(separator())

        summaryLabel.font = .systemFont(ofSize: 12, weight: .medium)
        stack.addArrangedSubview(summaryLabel)

        let done = NSButton(title: "完成", target: self, action: #selector(closeWindow))
        done.keyEquivalent = "\r"
        done.bezelStyle = .rounded
        done.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(done)
        NSLayoutConstraint.activate([
            done.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -24),
            done.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -18),
            done.widthAnchor.constraint(greaterThanOrEqualToConstant: 90)
        ])
    }

    private func sectionTitle(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        return label
    }

    private func wrappingLabel(_ text: String) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .systemFont(ofSize: 11)
        label.textColor = .secondaryLabelColor
        label.preferredMaxLayoutWidth = 472
        return label
    }

    private func separator() -> NSBox {
        let box = NSBox()
        box.boxType = .separator
        box.translatesAutoresizingMaskIntoConstraints = false
        box.widthAnchor.constraint(equalToConstant: 472).isActive = true
        return box
    }

    private func row(status: NSTextField, buttonTitle: String, action: Selector) -> NSStackView {
        status.font = .systemFont(ofSize: 12, weight: .medium)

        let button = NSButton(title: buttonTitle, target: self, action: action)
        button.bezelStyle = .rounded
        button.controlSize = .small

        let row = NSStackView(views: [status, NSView(), button])
        row.orientation = .horizontal
        row.spacing = 10
        row.alignment = .centerY
        row.translatesAutoresizingMaskIntoConstraints = false
        row.widthAnchor.constraint(equalToConstant: 472).isActive = true
        return row
    }

    // MARK: - State

    func refresh() {
        let accessibility = PermissionsManager.accessibilityState()
        let automation = PermissionsManager.automationState()

        apply(accessibility, to: accessibilityStatus)
        apply(automation, to: automationStatus)

        if accessibility == .granted && (automation == .granted || automation == .targetNotRunning) {
            summaryLabel.stringValue = "设置完成，可以使用 FinderJump。"
            summaryLabel.textColor = .systemGreen
        } else {
            summaryLabel.stringValue = "请完成上方标出的授权。"
            summaryLabel.textColor = .secondaryLabelColor
        }
    }

    private func apply(_ state: PermissionState, to label: NSTextField) {
        switch state {
        case .granted:
            label.stringValue = "● 已授权"
            label.textColor = .systemGreen
        case .denied:
            label.stringValue = "● 未授权"
            label.textColor = .systemRed
        case .undetermined:
            label.stringValue = "● 尚未请求授权"
            label.textColor = .systemOrange
        case .targetNotRunning:
            label.stringValue = "● Finder 未运行"
            label.textColor = .secondaryLabelColor
        }
    }

    // MARK: - Actions

    @objc private func openAccessibility() {
        PermissionsManager.openAccessibilitySettings()
    }

    @objc private func openAutomation() {
        PermissionsManager.openAutomationSettings()
    }

    @objc private func closeWindow() {
        close()
    }
}
