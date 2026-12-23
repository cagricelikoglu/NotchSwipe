import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

@MainActor
public final class AccessibilityManager {
    public init() {}

    public var hasAccessibilityTrust: Bool {
        AXIsProcessTrusted()
    }

    public var hasPostEventAccess: Bool {
        CGPreflightPostEventAccess()
    }

    public var needsRestartToApplyPermission: Bool {
        hasAccessibilityTrust && !hasPostEventAccess
    }

    public var isTrusted: Bool {
        hasAccessibilityTrust && hasPostEventAccess
    }

    @discardableResult
    public func requestPermissionIfNeeded() -> Bool {
        if !CGPreflightPostEventAccess() {
            CGRequestPostEventAccess()
        }
        if AXIsProcessTrusted() {
            return true
        }
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    public func openAccessibilitySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    public var canRelaunch: Bool {
        Bundle.main.bundleURL.pathExtension == "app"
    }

    public var wasRelaunchedForPermission: Bool {
        ProcessInfo.processInfo.arguments.contains(Self.relaunchArgument)
    }

    private static let relaunchArgument = "--notchswipe-relaunched"

    public func relaunchApplication() {
        guard canRelaunch else { return }
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        config.arguments = [Self.relaunchArgument]
        NSWorkspace.shared.openApplication(
            at: Bundle.main.bundleURL,
            configuration: config
        ) { _, error in
            guard error == nil else { return }
            Task { @MainActor in
                NSApplication.shared.terminate(nil)
            }
        }
    }

    public func openKeyboardShortcutsSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension") else {
            return
        }
        NSWorkspace.shared.open(url)
    }
}
