import AppKit
import Foundation

public enum RuntimeStatus: Equatable, Sendable {
    case active
    case pausedByUser
    case pausedFullScreen
    case noNotchDetected
    case missingAccessibility
    case shortcutDisabled
}

@MainActor
public final class NotchCoordinator {
    public let preferences: PreferencesStore
    public let accessibilityManager: AccessibilityManager
    public let actionDispatcher: SystemActionDispatching
    public let fullScreenDetector: FullScreenDetector
    public let spaceTransitionMonitor: SpaceTransitionMonitor

    public private(set) var status: RuntimeStatus = .noNotchDetected {
        didSet {
            if oldValue != status {
                onStatusChange?(status)
            }
        }
    }

    public var onStatusChange: ((RuntimeStatus) -> Void)?

    private var overlayWindow: NotchOverlayWindow?
    private let missionControlClickGuard = MissionControlClickGuard()
    nonisolated(unsafe) private var accessibilityPollTimer: Timer?
    nonisolated(unsafe) private var trustHealthCheckTimer: Timer?
    private var pendingAccessibilityRecheckWorkItems: [DispatchWorkItem] = []
    nonisolated(unsafe) private var deferredFullScreenHideTimer: Timer?
    private var didPromptAccessibilityThisSession: Bool = false
    nonisolated(unsafe) private var defaultObservers: [NSObjectProtocol] = []
    nonisolated(unsafe) private var workspaceObservers: [NSObjectProtocol] = []
    nonisolated(unsafe) private var distributedObservers: [NSObjectProtocol] = []
    private var isStarted: Bool = false

    public init(
        preferences: PreferencesStore,
        accessibilityManager: AccessibilityManager,
        actionDispatcher: SystemActionDispatching,
        fullScreenDetector: FullScreenDetector = FullScreenDetector(),
        spaceTransitionMonitor: SpaceTransitionMonitor = SpaceTransitionMonitor()
    ) {
        self.preferences = preferences
        self.accessibilityManager = accessibilityManager
        self.actionDispatcher = actionDispatcher
        self.fullScreenDetector = fullScreenDetector
        self.spaceTransitionMonitor = spaceTransitionMonitor

        self.preferences.onChange = { [weak self] in
            self?.refresh()
        }
        self.fullScreenDetector.onChange = { [weak self] _ in
            self?.refresh()
        }
        self.spaceTransitionMonitor.onTransitionStateChange = { [weak self] active in
            self?.handleSpaceTransitionStateChange(active)
        }
        self.spaceTransitionMonitor.onTrustRevoked = { [weak self] in
            self?.handleAccessibilityChanged()
        }
        self.missionControlClickGuard.onTrustRevoked = { [weak self] in
            self?.handleAccessibilityChanged()
        }
    }

    deinit {
        accessibilityPollTimer?.invalidate()
        trustHealthCheckTimer?.invalidate()
        deferredFullScreenHideTimer?.invalidate()
        for observer in defaultObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        let wsCenter = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers {
            wsCenter.removeObserver(observer)
        }
        let distributedCenter = DistributedNotificationCenter.default()
        for observer in distributedObservers {
            distributedCenter.removeObserver(observer)
        }
    }

    public func start() {
        guard !isStarted else {
            refresh()
            return
        }
        isStarted = true

        fullScreenDetector.start()
        spaceTransitionMonitor.start()

        let screenChanged = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.handleEnvironmentChange()
            }
        }
        defaultObservers = [screenChanged]

        let wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.handleEnvironmentChange()
            }
        }
        workspaceObservers = [wakeObserver]

        let accessibilityObserver = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.apple.accessibility.api"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.handleAccessibilityNotification()
            }
        }
        distributedObservers = [accessibilityObserver]

        refresh()
    }

    public func stop() {
        guard isStarted else { return }
        isStarted = false

        stopAccessibilityPolling()
        stopTrustHealthCheck()
        cancelPendingAccessibilityRechecks()
        cancelDeferredFullScreenHide()
        spaceTransitionMonitor.stop()
        fullScreenDetector.stop()

        for observer in defaultObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        defaultObservers.removeAll()

        let wsCenter = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers {
            wsCenter.removeObserver(observer)
        }
        workspaceObservers.removeAll()

        let distributedCenter = DistributedNotificationCenter.default()
        for observer in distributedObservers {
            distributedCenter.removeObserver(observer)
        }
        distributedObservers.removeAll()

        hideOverlay()
    }

    public func refresh() {
        overlayWindow?.interactionView.isInverted = preferences.invertSwipeDirection

        guard preferences.isEnabled else {
            stopAccessibilityPolling()
            stopTrustHealthCheck()
            hideOverlay()
            status = .pausedByUser
            return
        }

        guard let geometry = NotchGeometryProvider.activeNotchGeometry() else {
            stopAccessibilityPolling()
            stopTrustHealthCheck()
            hideOverlay()
            status = .noNotchDetected
            return
        }

        if preferences.pauseInFullScreen && fullScreenDetector.isFullScreenActive {
            stopTrustHealthCheck()
            if spaceTransitionMonitor.isTransitionActive {
                showOrUpdateOverlay(with: geometry, passiveVisualOnly: true)
                overlayWindow?.interactionView.visualLayer.setSpaceTransitionActive(true)
            } else {
                hideOverlay()
            }
            status = .pausedFullScreen
            return
        }

        cancelDeferredFullScreenHide()
        showOrUpdateOverlay(with: geometry, passiveVisualOnly: false)

        if !accessibilityManager.isTrusted {
            stopTrustHealthCheck()
            missionControlClickGuard.stop()
            spaceTransitionMonitor.stopEventTap()
            overlayWindow?.interactionView.resetVisualsAndState()
            status = .missingAccessibility
            startAccessibilityPollingIfNeeded()
            return
        }

        spaceTransitionMonitor.ensureEventTapStarted()
        stopAccessibilityPolling()
        startTrustHealthCheckIfNeeded()
        status = .active
    }

    internal func handleAccessibilityNotification() {
        // Immediately tear down all CGEventTaps before querying TCC so WindowServer
        // never stalls waiting on an active .defaultTap during permission revocation.
        stopTrustHealthCheck()
        missionControlClickGuard.stop()
        spaceTransitionMonitor.stopEventTap()
        overlayWindow?.interactionView.resetVisualsAndState()

        cancelPendingAccessibilityRechecks()
        guard isStarted else { return }

        // Defer re-evaluation until TCC finishes updating trust state.
        for delay in [0.25, 0.75] {
            let workItem = DispatchWorkItem { [weak self] in
                Task { @MainActor [weak self] in
                    self?.handleAccessibilityChanged()
                }
            }
            pendingAccessibilityRecheckWorkItems.append(workItem)
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: workItem)
        }
    }

    internal func handleAccessibilityChanged() {
        if !accessibilityManager.isTrusted {
            stopTrustHealthCheck()
            missionControlClickGuard.stop()
            spaceTransitionMonitor.stopEventTap()
            overlayWindow?.interactionView.resetVisualsAndState()
        }
        guard isStarted else { return }
        refresh()
    }

    private func startTrustHealthCheckIfNeeded() {
        guard isStarted, trustHealthCheckTimer == nil else { return }
        let timer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isStarted else { return }
                let tapSilentlyDisabled = self.missionControlClickGuard.isRunning && !self.missionControlClickGuard.isTapEnabled
                if !self.accessibilityManager.isTrusted || tapSilentlyDisabled {
                    self.handleAccessibilityChanged()
                }
            }
        }
        timer.tolerance = 0.5
        trustHealthCheckTimer = timer
    }

    private func stopTrustHealthCheck() {
        trustHealthCheckTimer?.invalidate()
        trustHealthCheckTimer = nil
    }

    private func cancelPendingAccessibilityRechecks() {
        for item in pendingAccessibilityRecheckWorkItems {
            item.cancel()
        }
        pendingAccessibilityRecheckWorkItems.removeAll()
    }

    private func startAccessibilityPollingIfNeeded() {
        guard isStarted, accessibilityPollTimer == nil else { return }
        let timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isStarted else { return }
                if self.accessibilityManager.isTrusted {
                    self.stopAccessibilityPolling()
                    self.refresh()
                } else if self.accessibilityManager.needsRestartToApplyPermission,
                          self.accessibilityManager.canRelaunch,
                          !self.accessibilityManager.wasRelaunchedForPermission {
                    self.stopAccessibilityPolling()
                    self.accessibilityManager.relaunchApplication()
                }
            }
        }
        timer.tolerance = 0.3
        accessibilityPollTimer = timer
    }

    private func stopAccessibilityPolling() {
        accessibilityPollTimer?.invalidate()
        accessibilityPollTimer = nil
    }

    private func cancelDeferredFullScreenHide() {
        deferredFullScreenHideTimer?.invalidate()
        deferredFullScreenHideTimer = nil
    }

    private func handleSpaceTransitionStateChange(_ active: Bool) {
        cancelDeferredFullScreenHide()

        guard preferences.isEnabled else { return }

        if active {
            guard let geometry = NotchGeometryProvider.activeNotchGeometry() else { return }
            let passiveVisualOnly = preferences.pauseInFullScreen && fullScreenDetector.isFullScreenActive
            showOrUpdateOverlay(with: geometry, passiveVisualOnly: passiveVisualOnly)
            overlayWindow?.interactionView.visualLayer.setSpaceTransitionActive(true)
        } else {
            overlayWindow?.interactionView.visualLayer.setSpaceTransitionActive(false)
            if preferences.pauseInFullScreen && fullScreenDetector.isFullScreenActive {
                deferredFullScreenHideTimer = Timer.scheduledTimer(withTimeInterval: 0.22, repeats: false) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        self.deferredFullScreenHideTimer = nil
                        if !self.spaceTransitionMonitor.isTransitionActive &&
                            self.preferences.pauseInFullScreen &&
                            self.fullScreenDetector.isFullScreenActive {
                            self.hideOverlay()
                        }
                    }
                }
            }
        }
    }

    private func handleEnvironmentChange() {
        fullScreenDetector.refreshState()
        refresh()
    }

    private func showOrUpdateOverlay(with geometry: NotchGeometry, passiveVisualOnly: Bool = false) {
        missionControlClickGuard.updateNotchGeometry(geometry)
        missionControlClickGuard.onPointerDown = { [weak self] point, timestamp in
            self?.overlayWindow?.interactionView.handlePointerDown(at: point, timestamp: timestamp)
        }
        missionControlClickGuard.onPointerDragged = { [weak self] point in
            self?.overlayWindow?.interactionView.handlePointerDragged(to: point)
        }
        missionControlClickGuard.onPointerUp = { [weak self] point, timestamp in
            self?.overlayWindow?.interactionView.handlePointerUp(at: point, timestamp: timestamp)
        }
        missionControlClickGuard.onPointerCancelled = { [weak self] in
            self?.overlayWindow?.interactionView.handlePointerCancelled()
        }
        if !passiveVisualOnly && accessibilityManager.isTrusted {
            missionControlClickGuard.startIfNeeded()
        } else {
            missionControlClickGuard.stop()
        }

        if let existing = overlayWindow {
            existing.ignoresMouseEvents = passiveVisualOnly
            existing.applyGeometry(geometry)
            existing.interactionView.isInverted = preferences.invertSwipeDirection
            existing.orderFrontRegardless()
            return
        }

        let window = NotchOverlayWindow(geometry: geometry)
        window.ignoresMouseEvents = passiveVisualOnly
        window.interactionView.isInverted = preferences.invertSwipeDirection
        window.interactionView.onMissionControl = { [weak self] in
            self?.actionDispatcher.triggerMissionControl()
        }
        window.interactionView.onSwitchSpace = { [weak self] direction in
            self?.handleSwitchSpace(direction)
        }
        window.orderFrontRegardless()
        overlayWindow = window
    }

    private func hideOverlay() {
        cancelDeferredFullScreenHide()
        missionControlClickGuard.stop()
        overlayWindow?.interactionView.resetVisualsAndState()
        overlayWindow?.orderOut(nil)
    }

    private func handleSwitchSpace(_ direction: SpaceDirection) {
        let result = actionDispatcher.switchSpace(direction)
        switch result {
        case .succeeded:
            spaceTransitionMonitor.notifyProgrammaticSpaceSwitch()
            status = .active
        case .missingAccessibilityPermission:
            status = .missingAccessibility
            startAccessibilityPollingIfNeeded()
            if accessibilityManager.needsRestartToApplyPermission,
               accessibilityManager.canRelaunch,
               !accessibilityManager.wasRelaunchedForPermission {
                accessibilityManager.relaunchApplication()
            } else if !didPromptAccessibilityThisSession {
                didPromptAccessibilityThisSession = true
                accessibilityManager.requestPermissionIfNeeded()
            }
        case .shortcutDisabled:
            status = .shortcutDisabled
        case .eventCreationFailed:
            break
        }
    }
}
