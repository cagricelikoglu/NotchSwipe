import AppKit
import Foundation

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate {
    private let preferences = PreferencesStore()
    private let accessibilityManager = AccessibilityManager()
    private let launchAtLoginManager = LaunchAtLoginManager()
    private lazy var actionDispatcher = SystemActionDispatcher(accessibilityManager: accessibilityManager)
    private lazy var coordinator = NotchCoordinator(
        preferences: preferences,
        accessibilityManager: accessibilityManager,
        actionDispatcher: actionDispatcher
    )
    private var statusBarController: StatusBarController?

    public func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.accessory)
        coordinator.start()
        if !accessibilityManager.isTrusted && !preferences.hasPromptedForAccessibility {
            preferences.hasPromptedForAccessibility = true
            accessibilityManager.requestPermissionIfNeeded()
            accessibilityManager.openAccessibilitySettings()
        }
        statusBarController = StatusBarController(
            preferences: preferences,
            accessibilityManager: accessibilityManager,
            launchAtLoginManager: launchAtLoginManager,
            coordinator: coordinator
        )
    }

    public func applicationWillTerminate(_ notification: Notification) {
        coordinator.stop()
    }
}
