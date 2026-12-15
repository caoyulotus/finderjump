import AppKit
import ApplicationServices

/// A separate AppKit panel so clicking does not activate FinderJump or
/// move keyboard focus away from the other application's file dialog.
final class FolderJumpPanel: NSObject {
    private let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: true)
    private let titleLabel = NSTextField(labelWithString: "Finder 当前文件夹")
    private let leftPadding: CGFloat = 12
    private let rightPadding: CGFloat = 10
    private let itemSpacing: CGFloat = 12
    private let pathLabel = NSTextField(labelWithString: "")
    private lazy var button = JumpButton(title: "跳转", target: self, action: #selector(jump))
    private var timer: Timer?
    private var trackedWindow: AXUIElement?
    private var displayedPath: String?
    private var nextFolderRefresh = TimeInterval.zero
    private var needsAutomation = false
    private var isHandlingClick = false
    private var hostApplicationURL: URL?

    func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
        refresh()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        hide()
    }

    deinit {
        timer?.invalidate()
    }

    override init() {
        super.init()
        panel.title = "Finder 当前文件夹"
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.animationBehavior = .none

        let background = NSVisualEffectView()
        background.material = .popover
        background.blendingMode = .behindWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 10
        background.layer?.masksToBounds = true
        panel.contentView = background

        titleLabel.font = .systemFont(ofSize: 10, weight: .semibold)
        titleLabel.textColor = .secondaryLabelColor
        pathLabel.font = .systemFont(ofSize: 12)
        pathLabel.lineBreakMode = .byTruncatingMiddle
        pathLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let labels = NSStackView(views: [titleLabel, pathLabel])
        labels.orientation = .vertical
        labels.alignment = .leading
        labels.spacing = 2

        button.isBordered = false
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
        let row = NSStackView(views: [labels, button])
        row.spacing = itemSpacing
        row.alignment = .centerY
        row.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: leftPadding),
            row.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -rightPadding),
            row.centerYAnchor.constraint(equalTo: background.centerYAnchor)
        ])
    }

    private func refresh() {
        guard !isHandlingClick else { return }
        guard AXIsProcessTrusted(),
              let host = NSWorkspace.shared.frontmostApplication,
              host.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              let dialog = PanelNavigator.frontmostDialogGeometry(),
              let screen = NSScreen.screens.max(by: {
                  overlap(of: $0.frame, with: dialog.frame) < overlap(of: $1.frame, with: dialog.frame)
              }),
              screen.frame.intersects(dialog.frame) else {
            hide()
            return
        }

        if hostApplicationURL != host.bundleURL {
            hostApplicationURL = host.bundleURL
            button.hostAccentColor = hostApplicationURL.flatMap(Bundle.init(url:)).flatMap {
                NSColor(named: NSColor.Name("AccentColor"), bundle: $0)
            }
        }
        let now = ProcessInfo.processInfo.systemUptime
        if trackedWindow.map({ !CFEqual($0, dialog.window) }) ?? true || now >= nextFolderRefresh {
            trackedWindow = dialog.window
            nextFolderRefresh = now + 1
            refreshFolder()
        }

        let visible = screen.visibleFrame
        let textWidth = max(titleLabel.intrinsicContentSize.width, pathLabel.intrinsicContentSize.width)
        let buttonWidth = button.intrinsicContentSize.width
        let contentWidth = ceil(leftPadding + textWidth + itemSpacing + buttonWidth + rightPadding)
        let width = min(contentWidth, dialog.frame.width, visible.width)
        let height: CGFloat = 48
        let gap: CGFloat = 6
        let below = dialog.frame.minY - height - gap
        let above = dialog.frame.maxY + gap
        let y: CGFloat
        if below >= visible.minY {
            y = below
        } else if above + height <= visible.maxY {
            y = above
        } else {
            hide()
            return
        }
        let x = min(max(dialog.frame.maxX - width, visible.minX), visible.maxX - width)
        let frame = CGRect(x: x, y: y, width: width, height: height)
        if panel.frame != frame {
            panel.setFrame(frame, display: true)
        }
        if !panel.isVisible {
            panel.orderFrontRegardless()
        }
    }

    private func overlap(of screen: CGRect, with dialog: CGRect) -> CGFloat {
        let intersection = screen.intersection(dialog)
        return intersection.width * intersection.height
    }

    private func hide() {
        if panel.isVisible { panel.orderOut(nil) }
        trackedWindow = nil
    }

    private func refreshFolder() {
        let permission = PermissionsManager.automationState()
        needsAutomation = permission == .denied || permission == .undetermined
        displayedPath = permission == .granted ? FinderQuery.frontWindowFolder() : nil
        pathLabel.stringValue = displayedPath ?? (
            needsAutomation ? "需要允许 FinderJump 访问 Finder" : "没有打开的 Finder 文件夹"
        )
        pathLabel.toolTip = displayedPath
        button.title = needsAutomation ? "授权…" : "跳转"
        button.isEnabled = displayedPath != nil || needsAutomation
        button.needsDisplay = true
    }

    @objc private func jump() {
        guard let window = trackedWindow,
              let current = PanelNavigator.frontmostDialogGeometry(),
              CFEqual(window, current.window) else {
            hide()
            return
        }

        isHandlingClick = true
        defer {
            isHandlingClick = false
            nextFolderRefresh = 0
        }
        if needsAutomation {
            hide()
            if PermissionsManager.automationState(promptIfNeeded: true) == .denied {
                PermissionsManager.openAutomationSettings()
            }
            return
        }

        guard let path = displayedPath else { return }
        switch PanelNavigator.navigate(to: path, expectedWindow: window) {
        case .navigated(let strategy):
            Log.info("Folder panel navigated via strategy \(strategy)")
        case .failed(let message):
            Log.error("Folder panel navigation failed: \(message)")
            NSSound.beep()
        case .noFileDialog:
            hide()
        }
    }
}

private final class JumpButton: NSButton {
    private let labelFont = NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
    var hostAccentColor: NSColor? {
        didSet { needsDisplay = true }
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: max(80, ceil((title as NSString).size(withAttributes: [.font: labelFont]).width) + 22),
               height: 24)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func highlight(_ flag: Bool) {
        super.highlight(flag)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        // A native bezel is dimmed when this nonactivating panel isn't key.
        // Draw the face here while retaining NSButton's tracking and AX action.
        // An explicitly selected system accent overrides app accent assets.
        let usesAppAccent = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["AppleAccentColor"] == nil
        let accent = (usesAppAccent ? hostAccentColor : nil) ?? .controlAccentColor
        let fill = isEnabled
            ? accent.withAlphaComponent(isHighlighted ? 0.78 : 1)
            : NSColor.quaternaryLabelColor
        fill.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()

        let label = NSAttributedString(string: title, attributes: [
            .font: labelFont,
            .foregroundColor: isEnabled ? NSColor.alternateSelectedControlTextColor
                                         : NSColor.disabledControlTextColor
        ])
        let size = label.size()
        label.draw(at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2))
    }
}
