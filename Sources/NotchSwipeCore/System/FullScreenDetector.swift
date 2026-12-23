import AppKit
import Foundation

@MainActor
public final class FullScreenDetector {
    public private(set) var isFullScreenActive: Bool = false
    public var onChange: ((Bool) -> Void)?

    nonisolated(unsafe) private var workspaceObservers: [NSObjectProtocol] = []
    nonisolated(unsafe) private var defaultObservers: [NSObjectProtocol] = []

    public init() {}

    deinit {
        let wsCenter = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers {
            wsCenter.removeObserver(observer)
        }
        for observer in defaultObservers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    public func start() {
        guard workspaceObservers.isEmpty && defaultObservers.isEmpty else {
            refreshState()
            return
        }

        let wsCenter = NSWorkspace.shared.notificationCenter
        let appActivated = wsCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refreshState()
            }
        }
        let spaceChanged = wsCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refreshState()
            }
        }
        workspaceObservers = [appActivated, spaceChanged]

        let screenChanged = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refreshState()
            }
        }
        defaultObservers = [screenChanged]

        refreshState()
    }

    public func stop() {
        let wsCenter = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers {
            wsCenter.removeObserver(observer)
        }
        workspaceObservers.removeAll()

        for observer in defaultObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        defaultObservers.removeAll()
    }

    public func refreshState() {
        let active = evaluateFullScreen()
        guard active != isFullScreenActive else { return }
        isFullScreenActive = active
        onChange?(active)
    }

    private func evaluateFullScreen() -> Bool {
        guard let screen = targetNotchedScreen() else {
            return false
        }
        guard screen.visibleFrame.maxY >= screen.frame.maxY - 1.0 else {
            return false
        }
        guard let frontmostPID = NSWorkspace.shared.frontmostApplication?.processIdentifier else {
            return false
        }
        return frontmostAppCoversScreen(pid: frontmostPID, screen: screen)
    }

    private func frontmostAppCoversScreen(pid: pid_t, screen: NSScreen) -> Bool {
        guard let windowList = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return false
        }

        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let cgScreenRect = CGRect(
            x: screen.frame.minX,
            y: primaryHeight - screen.frame.maxY,
            width: screen.frame.width,
            height: screen.frame.height
        )
        let tolerance: CGFloat = 2.0

        for info in windowList {
            guard let ownerPID = info[kCGWindowOwnerPID as String] as? pid_t,
                  ownerPID == pid else {
                continue
            }
            let layer = (info[kCGWindowLayer as String] as? Int) ?? 0
            guard layer == 0 else {
                continue
            }
            guard let boundsDict = info[kCGWindowBounds as String] as? [String: Any],
                  let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary) else {
                continue
            }

            let covers = bounds.minX <= cgScreenRect.minX + tolerance &&
                bounds.minY <= cgScreenRect.minY + tolerance &&
                bounds.maxX >= cgScreenRect.maxX - tolerance &&
                bounds.maxY >= cgScreenRect.maxY - tolerance

            if covers {
                return true
            }
        }

        return false
    }

    private func targetNotchedScreen() -> NSScreen? {
        if let main = NSScreen.main, NotchGeometryProvider.geometry(for: main) != nil {
            return main
        }
        return NSScreen.screens.first { NotchGeometryProvider.geometry(for: $0) != nil }
    }
}
