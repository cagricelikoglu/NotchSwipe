import AppKit
import Foundation

@MainActor
public final class StatusBarController: NSObject, NSMenuDelegate {
    private let statusItem: NSStatusItem
    private let menu = NSMenu()

    private let preferences: PreferencesStore
    private let accessibilityManager: AccessibilityManager
    private let launchAtLoginManager: LaunchAtLoginManager
    private let coordinator: NotchCoordinator

    private let statusLabelItem = NSMenuItem(title: "Status: Checking...", action: nil, keyEquivalent: "")
    private let versionLabelItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let enabledItem = NSMenuItem(title: "Enabled", action: #selector(toggleEnabled), keyEquivalent: "")
    private let invertItem = NSMenuItem(title: "Invert Swipe Direction", action: #selector(toggleInvert), keyEquivalent: "")
    private let fullScreenItem = NSMenuItem(title: "Pause in Full-Screen Apps", action: #selector(togglePauseInFullScreen), keyEquivalent: "")
    private let launchAtLoginItem = NSMenuItem(title: "Launch at Login", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
    private let accessibilityItem = NSMenuItem(title: "Accessibility", action: #selector(handleAccessibilityAction), keyEquivalent: "")
    private let shortcutWarningItem = NSMenuItem(title: "Enable Space Shortcuts in Settings...", action: #selector(openKeyboardShortcuts), keyEquivalent: "")

    public init(
        preferences: PreferencesStore,
        accessibilityManager: AccessibilityManager,
        launchAtLoginManager: LaunchAtLoginManager,
        coordinator: NotchCoordinator
    ) {
        self.preferences = preferences
        self.accessibilityManager = accessibilityManager
        self.launchAtLoginManager = launchAtLoginManager
        self.coordinator = coordinator
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()

        configureStatusButton()
        configureMenu()
        let previousHandler = coordinator.onStatusChange
        coordinator.onStatusChange = { [weak self] newStatus in
            previousHandler?(newStatus)
            self?.syncStatusButtonAppearance(for: newStatus)
        }
        syncMenuState()
    }

    private func configureStatusButton() {
        guard let button = statusItem.button else { return }
        button.image = Self.makeTemplateIcon()
        button.image?.isTemplate = true
        button.toolTip = "NotchSwipe"
    }

    private static func makeTemplateIcon() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor.black.setStroke()
            NSColor.black.setFill()

            // Outer screen bezel outline (pixel-grid aligned for 1x & 2x crispness)
            let screenRect = NSRect(x: 1.5, y: 3.5, width: rect.width - 3.0, height: rect.height - 7.0)
            let outline = NSBezierPath(roundedRect: screenRect, xRadius: 2.25, yRadius: 2.25)
            outline.lineWidth = 1.5
            outline.stroke()

            // Top center notch cutout (straight top flush with bezel)
            let notchWidth: CGFloat = 6.0
            let notchHeight: CGFloat = 2.5
            let notchRect = NSRect(
                x: (rect.width - notchWidth) * 0.5,
                y: screenRect.maxY - notchHeight,
                width: notchWidth,
                height: notchHeight
            )
            let notchPath = NSBezierPath(roundedRect: notchRect, xRadius: 0.75, yRadius: 0.75)
            notchPath.fill()

            return true
        }
        image.isTemplate = true
        return image
    }

    private func configureMenu() {
        menu.delegate = self

        statusLabelItem.isEnabled = false
        menu.addItem(statusLabelItem)
        menu.addItem(.separator())

        enabledItem.target = self
        menu.addItem(enabledItem)

        invertItem.target = self
        menu.addItem(invertItem)

        fullScreenItem.target = self
        menu.addItem(fullScreenItem)

        menu.addItem(.separator())

        launchAtLoginItem.target = self
        menu.addItem(launchAtLoginItem)

        accessibilityItem.target = self
        menu.addItem(accessibilityItem)

        shortcutWarningItem.target = self
        shortcutWarningItem.isHidden = true
        menu.addItem(shortcutWarningItem)

        menu.addItem(.separator())

        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
        versionLabelItem.title = "NotchSwipe v\(version)"
        versionLabelItem.isEnabled = false
        menu.addItem(versionLabelItem)

        let quitItem = NSMenuItem(
            title: "Quit NotchSwipe",
            action: #selector(quitApp),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    public func menuWillOpen(_ menu: NSMenu) {
        coordinator.refresh()
        syncMenuState()
    }

    private func syncMenuState() {
        let status = coordinator.status
        statusLabelItem.title = Self.statusDescription(for: status)
        syncStatusButtonAppearance(for: status)

        enabledItem.state = preferences.isEnabled ? .on : .off
        invertItem.state = preferences.invertSwipeDirection ? .on : .off
        fullScreenItem.state = preferences.pauseInFullScreen ? .on : .off

        let loginSupported = launchAtLoginManager.isSupported
        launchAtLoginItem.isEnabled = loginSupported
        launchAtLoginItem.state = loginSupported && launchAtLoginManager.isEnabled ? .on : .off

        if accessibilityManager.isTrusted {
            accessibilityItem.title = "Accessibility: Granted ✓"
            accessibilityItem.isEnabled = false
        } else if accessibilityManager.needsRestartToApplyPermission {
            accessibilityItem.title = "Restart NotchSwipe to Apply Permission"
            accessibilityItem.isEnabled = true
        } else {
            accessibilityItem.title = "Grant Accessibility Permission..."
            accessibilityItem.isEnabled = true
        }

        shortcutWarningItem.isHidden = (status != .shortcutDisabled)
    }

    private func syncStatusButtonAppearance(for status: RuntimeStatus) {
        guard let button = statusItem.button else { return }
        switch status {
        case .active:
            button.appearsDisabled = false
            button.toolTip = "NotchSwipe — Active"
        case .pausedByUser:
            button.appearsDisabled = true
            button.toolTip = "NotchSwipe — Paused"
        case .pausedFullScreen:
            button.appearsDisabled = true
            button.toolTip = "NotchSwipe — Paused (Full-Screen App)"
        case .noNotchDetected:
            button.appearsDisabled = true
            button.toolTip = "NotchSwipe — No Notched Display Detected"
        case .missingAccessibility:
            button.appearsDisabled = false
            button.toolTip = "NotchSwipe — Needs Accessibility Permission"
        case .shortcutDisabled:
            button.appearsDisabled = false
            button.toolTip = "NotchSwipe — Space Shortcuts Disabled"
        }
    }

    private static func statusDescription(for status: RuntimeStatus) -> String {
        switch status {
        case .active:
            return "Status: Active"
        case .pausedByUser:
            return "Status: Paused"
        case .pausedFullScreen:
            return "Status: Paused (Full-Screen App)"
        case .noNotchDetected:
            return "Status: No Notched Display Detected"
        case .missingAccessibility:
            return "Status: Needs Accessibility Permission"
        case .shortcutDisabled:
            return "Status: Space Shortcuts Disabled"
        }
    }

    @objc private func toggleEnabled() {
        preferences.isEnabled.toggle()
        syncMenuState()
    }

    @objc private func toggleInvert() {
        preferences.invertSwipeDirection.toggle()
        syncMenuState()
    }

    @objc private func togglePauseInFullScreen() {
        preferences.pauseInFullScreen.toggle()
        syncMenuState()
    }

    @objc private func toggleLaunchAtLogin() {
        guard launchAtLoginManager.isSupported else { return }
        _ = launchAtLoginManager.setEnabled(!launchAtLoginManager.isEnabled)
        syncMenuState()
    }

    @objc private func handleAccessibilityAction() {
        if accessibilityManager.needsRestartToApplyPermission {
            accessibilityManager.relaunchApplication()
            return
        }
        guard !accessibilityManager.isTrusted else { return }
        accessibilityManager.requestPermissionIfNeeded()
        accessibilityManager.openAccessibilitySettings()
    }

    @objc private func openKeyboardShortcuts() {
        accessibilityManager.openKeyboardShortcutsSettings()
    }

    @objc private func quitApp() {
        NSApplication.shared.terminate(nil)
    }
}
