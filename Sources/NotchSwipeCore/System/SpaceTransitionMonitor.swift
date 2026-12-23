import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

@MainActor
public final class SpaceTransitionMonitor {
    private static let dockSwipeHIDType: Int64 = 23       // kIOHIDEventTypeDockSwipe
    private static let horizontalMotion: Int64 = 1        // kCGGestureMotionHorizontal
    private static let verticalMotion: Int64 = 2          // kCGGestureMotionVertical
    private static let phaseBegan: Int64 = 1
    private static let phaseChanged: Int64 = 2
    private static let phaseEnded: Int64 = 4
    private static let phaseCancelled: Int64 = 8

    public var onTransitionStateChange: ((Bool) -> Void)?
    public var onTrustRevoked: (() -> Void)?
    public private(set) var isTransitionActive: Bool = false

    private let gestureSettleDuration: TimeInterval
    private let spaceChangeSettleDuration: TimeInterval
    private let programmaticSettleDuration: TimeInterval
    private let gestureWatchdogDuration: TimeInterval
    private let trustProvider: () -> Bool
    private let nowProvider: () -> TimeInterval
    private let maxDisablesInWindow: Int
    private let disableWindowDuration: TimeInterval
    private var recentDisableTimestamps: [TimeInterval] = []

    private var isStarted: Bool = false
    private var isGestureInProgress: Bool = false
    nonisolated(unsafe) private var settleTimer: Timer?
    nonisolated(unsafe) private var gestureWatchdogTimer: Timer?
    nonisolated(unsafe) private var workspaceObserver: NSObjectProtocol?

    nonisolated(unsafe) private var eventTap: CFMachPort?
    nonisolated(unsafe) private var runLoopSource: CFRunLoopSource?

    public init(
        gestureSettleDuration: TimeInterval = 0.28,
        spaceChangeSettleDuration: TimeInterval = 0.22,
        programmaticSettleDuration: TimeInterval = 0.38,
        gestureWatchdogDuration: TimeInterval = 0.65,
        trustProvider: @escaping () -> Bool = { AXIsProcessTrusted() && CGPreflightPostEventAccess() },
        nowProvider: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        maxDisablesInWindow: Int = 1,
        disableWindowDuration: TimeInterval = 2.0
    ) {
        self.gestureSettleDuration = gestureSettleDuration
        self.spaceChangeSettleDuration = spaceChangeSettleDuration
        self.programmaticSettleDuration = programmaticSettleDuration
        self.gestureWatchdogDuration = gestureWatchdogDuration
        self.trustProvider = trustProvider
        self.nowProvider = nowProvider
        self.maxDisablesInWindow = maxDisablesInWindow
        self.disableWindowDuration = disableWindowDuration
    }

    deinit {
        settleTimer?.invalidate()
        gestureWatchdogTimer?.invalidate()
        if let observer = workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        if let tap = eventTap, CFMachPortIsValid(tap) {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
    }

    public func start() {
        guard !isStarted else {
            ensureEventTapStarted()
            return
        }
        isStarted = true

        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.handleActiveSpaceDidChange()
            }
        }

        ensureEventTapStarted()
    }

    public func stop() {
        guard isStarted else { return }
        isStarted = false

        cancelTimers()
        isGestureInProgress = false

        if let observer = workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            workspaceObserver = nil
        }

        stopEventTap()
        setTransitionActive(false)
    }

    public func stopEventTap() {
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = nil
        }
        if let tap = eventTap {
            if CFMachPortIsValid(tap) {
                CGEvent.tapEnable(tap: tap, enable: false)
                CFMachPortInvalidate(tap)
            }
            eventTap = nil
        }
    }

    public func ensureEventTapStarted() {
        guard isStarted, trustProvider() else { return }

        if let tap = eventTap {
            if CFMachPortIsValid(tap) {
                if !CGEvent.tapIsEnabled(tap: tap) {
                    CGEvent.tapEnable(tap: tap, enable: true)
                }
                return
            }
            stopEventTap()
        }

        // 29 = NSEventTypeGesture, 30 = kCGSEventDockControl (trackpad/Magic Mouse & synthetic DockSwipe)
        let mask: CGEventMask = (1 << 29) | (1 << 30)
        let userInfo = Unmanaged.passUnretained(self).toOpaque()

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: { _, type, event, refcon -> Unmanaged<CGEvent>? in
                guard let refcon else {
                    return Unmanaged.passUnretained(event)
                }
                let monitor = Unmanaged<SpaceTransitionMonitor>.fromOpaque(refcon).takeUnretainedValue()
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    MainActor.assumeIsolated {
                        monitor.reenableTapIfNeeded(reason: type)
                    }
                    return Unmanaged.passUnretained(event)
                }

                func eventField(_ raw: UInt32) -> CGEventField {
                    unsafeBitCast(raw, to: CGEventField.self)
                }

                let hidType = event.getIntegerValueField(eventField(110))
                let motion = event.getIntegerValueField(eventField(123))
                let phase = event.getIntegerValueField(eventField(132))
                let progress = event.getDoubleValueField(eventField(124))

                MainActor.assumeIsolated {
                    monitor.handleDockSwipeEvent(
                        hidType: hidType,
                        motion: motion,
                        phase: phase,
                        progress: progress
                    )
                }
                return Unmanaged.passUnretained(event)
            },
            userInfo: userInfo
        ) else {
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        eventTap = tap
        runLoopSource = source
    }

    public func notifyProgrammaticSpaceSwitch() {
        setTransitionActive(true)
        if !isGestureInProgress {
            scheduleSettle(after: programmaticSettleDuration)
        }
    }

    internal func handleActiveSpaceDidChange() {
        setTransitionActive(true)
        if !isGestureInProgress {
            scheduleSettle(after: spaceChangeSettleDuration)
        }
    }

    internal func handleDockSwipeEvent(
        hidType: Int64,
        motion: Int64,
        phase: Int64,
        progress: Double
    ) {
        guard hidType == Self.dockSwipeHIDType else { return }

        let isHorizontal = (motion == Self.horizontalMotion)
            || (motion == 0 && abs(progress) > 1e-5)

        switch phase {
        case Self.phaseBegan, Self.phaseChanged:
            if isHorizontal {
                isGestureInProgress = true
                cancelSettleTimer()
                setTransitionActive(true)
                scheduleGestureWatchdog()
            } else if motion == Self.verticalMotion && isGestureInProgress {
                isGestureInProgress = false
                cancelWatchdogTimer()
                scheduleSettle(after: 0.12)
            }
        case Self.phaseEnded, Self.phaseCancelled:
            if isGestureInProgress || isTransitionActive {
                isGestureInProgress = false
                cancelWatchdogTimer()
                scheduleSettle(after: gestureSettleDuration)
            }
        default:
            break
        }
    }

    internal func reenableTapIfNeeded(reason: CGEventType = .tapDisabledByTimeout) {
        let now = nowProvider()
        recentDisableTimestamps = recentDisableTimestamps.filter { now - $0 <= disableWindowDuration }
        recentDisableTimestamps.append(now)

        let shouldStop = (reason == .tapDisabledByUserInput)
            || recentDisableTimestamps.count >= maxDisablesInWindow
            || !trustProvider()

        if shouldStop {
            stopEventTap()
            DispatchQueue.main.async { [weak self] in
                self?.onTrustRevoked?()
            }
            return
        }

        if let tap = eventTap, CFMachPortIsValid(tap) {
            CGEvent.tapEnable(tap: tap, enable: true)
        }
    }

    private func setTransitionActive(_ active: Bool) {
        guard isTransitionActive != active else { return }
        isTransitionActive = active
        onTransitionStateChange?(active)
    }

    private func scheduleSettle(after delay: TimeInterval) {
        cancelSettleTimer()
        settleTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.settleTimer = nil
                guard !self.isGestureInProgress else { return }
                self.setTransitionActive(false)
            }
        }
    }

    private func scheduleGestureWatchdog() {
        cancelWatchdogTimer()
        gestureWatchdogTimer = Timer.scheduledTimer(withTimeInterval: gestureWatchdogDuration, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.gestureWatchdogTimer = nil
                self.isGestureInProgress = false
                self.scheduleSettle(after: self.gestureSettleDuration)
            }
        }
    }

    private func cancelSettleTimer() {
        settleTimer?.invalidate()
        settleTimer = nil
    }

    private func cancelWatchdogTimer() {
        gestureWatchdogTimer?.invalidate()
        gestureWatchdogTimer = nil
    }

    private func cancelTimers() {
        cancelSettleTimer()
        cancelWatchdogTimer()
    }
}
