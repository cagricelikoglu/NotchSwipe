import AppKit
import CoreGraphics
import Foundation
import os

public enum SpaceSwitchResult: Equatable, Sendable {
    case succeeded
    case missingAccessibilityPermission
    case shortcutDisabled
    case eventCreationFailed
}

public enum SyntheticKeyEventKind: Equatable, Sendable {
    case flagsChanged
    case keyDown
    case keyUp
}

public struct SyntheticKeyEvent: Equatable, Sendable {
    public let keyCode: CGKeyCode
    public let kind: SyntheticKeyEventKind
    public let keyDown: Bool
    public let flags: CGEventFlags

    public init(
        keyCode: CGKeyCode,
        kind: SyntheticKeyEventKind,
        keyDown: Bool,
        flags: CGEventFlags
    ) {
        self.keyCode = keyCode
        self.kind = kind
        self.keyDown = keyDown
        self.flags = flags
    }
}

public enum DockSwipeStyle: Equatable, Sendable {
    case switchSpace
    case boundaryPeek
}

public struct DockSwipeStep: Equatable, Sendable {
    public let phase: Int64
    public let progress: Double
    public let velocity: Double
    public let delay: TimeInterval

    public init(phase: Int64, progress: Double, velocity: Double, delay: TimeInterval = 0) {
        self.phase = phase
        self.progress = progress
        self.velocity = velocity
        self.delay = delay
    }
}

@MainActor
public protocol SystemActionDispatching: AnyObject {
    func triggerMissionControl()
    func switchSpace(_ direction: SpaceDirection) -> SpaceSwitchResult
}

@MainActor
public final class SystemActionDispatcher: SystemActionDispatching {
    private nonisolated static let modifierKeyMap: [(flag: CGEventFlags, keyCode: CGKeyCode)] = [
        (.maskControl, CGKeyCode(59)),   // kVK_Control
        (.maskAlternate, CGKeyCode(58)), // kVK_Option
        (.maskShift, CGKeyCode(56)),     // kVK_Shift
        (.maskCommand, CGKeyCode(55))    // kVK_Command
    ]

    private let logger = Logger(subsystem: "io.github.notchswipe.app", category: "SpaceSwitch")
    private let accessibilityManager: AccessibilityManager
    private let boundaryDetector: SpaceBoundaryDetecting

    private var activeSwipeWorkItems: [DispatchWorkItem] = []
    private var swipeGeneration: UInt64 = 0
    private var isSwipeActive: Bool = false
    private var lastPostedProgress: Double = 0

    public init(
        accessibilityManager: AccessibilityManager,
        boundaryDetector: SpaceBoundaryDetecting = SpaceBoundaryDetector()
    ) {
        self.accessibilityManager = accessibilityManager
        self.boundaryDetector = boundaryDetector
    }

    public nonisolated static func buildDockSwipeSequence(
        for direction: SpaceDirection,
        style: DockSwipeStyle = .switchSpace
    ) -> [DockSwipeStep] {
        let sign: Double = (direction == .right) ? 1.0 : -1.0
        let frameInterval: TimeInterval = 0.008 // 125 Hz smooth trackpad cadence
        let initialSeed = 1e-4 * sign

        switch style {
        case .switchSpace:
            let changedFrames = 14 // 112 ms brisk, smooth human swipe glide
            let peakProgress = 0.60
            let exitVelocity = 3.6 * sign

            var steps: [DockSwipeStep] = []
            steps.reserveCapacity(changedFrames + 2)
            steps.append(DockSwipeStep(phase: 1, progress: initialSeed, velocity: 0, delay: 0))

            for i in 1...changedFrames {
                let u = Double(i) / Double(changedFrames)
                // Smooth human-hand swipe profile: zero-jerk start, steady natural mid-glide,
                // gentle forward momentum into lift-off so macOS completes the transition smoothly.
                let smoothstep = u * u * (3.0 - 2.0 * u)
                let naturalRamp = 1.0 - cos(.pi * u * 0.5)
                let eased = 0.55 * smoothstep + 0.45 * naturalRamp
                let progress = peakProgress * eased * sign
                steps.append(
                    DockSwipeStep(
                        phase: 2,
                        progress: progress,
                        velocity: 0,
                        delay: Double(i) * frameInterval
                    )
                )
            }

            steps.append(
                DockSwipeStep(
                    phase: 4,
                    progress: peakProgress * sign,
                    velocity: exitVelocity,
                    delay: Double(changedFrames + 1) * frameInterval
                )
            )
            return steps

        case .boundaryPeek:
            let changedFrames = 11 // 88 ms subtle rubber-band nudge
            let peakProgress = 0.09

            var steps: [DockSwipeStep] = []
            steps.reserveCapacity(changedFrames + 2)
            steps.append(DockSwipeStep(phase: 1, progress: initialSeed, velocity: 0, delay: 0))

            for i in 1...changedFrames {
                let u = Double(i) / Double(changedFrames)
                let eased = u * u * (3.0 - 2.0 * u)
                let progress = peakProgress * eased * sign
                steps.append(
                    DockSwipeStep(
                        phase: 2,
                        progress: progress,
                        velocity: 0,
                        delay: Double(i) * frameInterval
                    )
                )
            }

            // Release with zero velocity so Dock immediately and gently springs back
            steps.append(
                DockSwipeStep(
                    phase: 4,
                    progress: peakProgress * sign,
                    velocity: 0,
                    delay: Double(changedFrames + 1) * frameInterval
                )
            )
            return steps
        }
    }

    public nonisolated static func buildKeyEventSequence(for binding: HotKeyBinding) -> [SyntheticKeyEvent] {
        let allowedModifiers: CGEventFlags = [
            .maskControl,
            .maskAlternate,
            .maskShift,
            .maskCommand,
            .maskSecondaryFn
        ]
        var effectiveFlags = binding.modifiers.intersection(allowedModifiers)
        if (CGKeyCode(123)...CGKeyCode(126)).contains(binding.keyCode) {
            effectiveFlags.insert(.maskSecondaryFn)
        }
        let activeModifiers = modifierKeyMap.filter { effectiveFlags.contains($0.flag) }

        var events: [SyntheticKeyEvent] = []
        events.reserveCapacity(activeModifiers.count * 2 + 2)

        var currentFlags: CGEventFlags = []
        for modifier in activeModifiers {
            currentFlags.insert(modifier.flag)
            events.append(
                SyntheticKeyEvent(
                    keyCode: modifier.keyCode,
                    kind: .flagsChanged,
                    keyDown: true,
                    flags: currentFlags
                )
            )
        }

        events.append(
            SyntheticKeyEvent(
                keyCode: binding.keyCode,
                kind: .keyDown,
                keyDown: true,
                flags: effectiveFlags
            )
        )
        events.append(
            SyntheticKeyEvent(
                keyCode: binding.keyCode,
                kind: .keyUp,
                keyDown: false,
                flags: effectiveFlags
            )
        )

        for modifier in activeModifiers.reversed() {
            currentFlags.remove(modifier.flag)
            events.append(
                SyntheticKeyEvent(
                    keyCode: modifier.keyCode,
                    kind: .flagsChanged,
                    keyDown: false,
                    flags: currentFlags
                )
            )
        }

        return events
    }

    public func triggerMissionControl() {
        let missionControlURL = URL(fileURLWithPath: "/System/Applications/Mission Control.app")
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(
            at: missionControlURL,
            configuration: configuration,
            completionHandler: nil
        )
    }

    public func switchSpace(_ direction: SpaceDirection) -> SpaceSwitchResult {
        let hasAX = accessibilityManager.hasAccessibilityTrust
        let hasPostEvent = accessibilityManager.hasPostEventAccess
        let boundaryState = boundaryDetector.boundaryState(for: direction)
        let style: DockSwipeStyle = (boundaryState == .boundary) ? .boundaryPeek : .switchSpace
        logger.info("switchSpace(direction: \(String(describing: direction), privacy: .public), style: \(String(describing: style), privacy: .public), hasAX: \(hasAX, privacy: .public), hasPostEvent: \(hasPostEvent, privacy: .public))")

        guard accessibilityManager.isTrusted else {
            return .missingAccessibilityPermission
        }

        let sequence = Self.buildDockSwipeSequence(for: direction, style: style)
        guard CGEvent(source: nil) != nil else {
            if style == .switchSpace {
                return triggerKeyShortcutFallback(for: direction)
            }
            return .eventCreationFailed
        }

        cancelInFlightSwipeIfNeeded()
        swipeGeneration &+= 1
        let generation = swipeGeneration

        let eventSource = CGEventSource(stateID: .hidSystemState)
        let baseDelay: TimeInterval = 0.010
        var scheduledItems: [DispatchWorkItem] = []
        scheduledItems.reserveCapacity(sequence.count)

        for (index, step) in sequence.enumerated() {
            let isLast = (index == sequence.count - 1)
            let workItem = DispatchWorkItem { [weak self] in
                guard let self, self.swipeGeneration == generation else { return }
                guard self.accessibilityManager.isTrusted else {
                    for item in self.activeSwipeWorkItems {
                        item.cancel()
                    }
                    self.activeSwipeWorkItems.removeAll()
                    self.isSwipeActive = false
                    self.lastPostedProgress = 0
                    return
                }
                Self.postDockSwipeStep(step, source: eventSource)
                if step.phase == 4 || isLast {
                    self.isSwipeActive = false
                    self.lastPostedProgress = 0
                    self.activeSwipeWorkItems.removeAll()
                } else {
                    self.isSwipeActive = true
                    self.lastPostedProgress = step.progress
                }
            }
            scheduledItems.append(workItem)
            DispatchQueue.main.asyncAfter(deadline: .now() + baseDelay + step.delay, execute: workItem)
        }

        activeSwipeWorkItems = scheduledItems
        return .succeeded
    }

    private func triggerKeyShortcutFallback(for direction: SpaceDirection) -> SpaceSwitchResult {
        let binding = SymbolicHotKeyReader.binding(for: direction)
        guard binding.isEnabled else {
            logger.warning("Symbolic hotkey disabled for \(String(describing: direction), privacy: .public)")
            return .shortcutDisabled
        }
        return Self.postKeyEventSequence(for: binding) ? .succeeded : .eventCreationFailed
    }

    private func cancelInFlightSwipeIfNeeded() {
        swipeGeneration &+= 1
        for item in activeSwipeWorkItems {
            item.cancel()
        }
        activeSwipeWorkItems.removeAll()

        if isSwipeActive {
            Self.postDockSwipeStep(
                DockSwipeStep(phase: 4, progress: lastPostedProgress, velocity: 0),
                source: CGEventSource(stateID: .hidSystemState)
            )
            isSwipeActive = false
            lastPostedProgress = 0
        }
    }

    private static func postDockSwipeStep(_ step: DockSwipeStep, source: CGEventSource?) {
        guard let event = CGEvent(source: source) else { return }
        func eventField(_ raw: UInt32) -> CGEventField {
            unsafeBitCast(raw, to: CGEventField.self)
        }

        event.flags = []
        event.setIntegerValueField(eventField(55), value: 30)          // kCGSEventDockControl
        event.setIntegerValueField(eventField(110), value: 23)         // kIOHIDEventTypeDockSwipe
        event.setIntegerValueField(eventField(132), value: step.phase) // gesture phase
        event.setDoubleValueField(eventField(124), value: step.progress)
        event.setIntegerValueField(eventField(123), value: 1)          // kCGGestureMotionHorizontal
        if step.phase == 4 {
            event.setDoubleValueField(eventField(129), value: step.velocity)
            event.setDoubleValueField(eventField(130), value: 0.0)
        }
        event.post(tap: .cgSessionEventTap)
    }

    @discardableResult
    private static func postKeyEventSequence(for binding: HotKeyBinding) -> Bool {
        guard let source = CGEventSource(stateID: .hidSystemState) else {
            return false
        }
        let sequence = buildKeyEventSequence(for: binding)
        for item in sequence {
            guard let event = CGEvent(
                keyboardEventSource: source,
                virtualKey: item.keyCode,
                keyDown: item.keyDown
            ) else {
                return false
            }
            if item.kind == .flagsChanged {
                event.type = .flagsChanged
            }
            event.flags = item.flags
            event.post(tap: .cgSessionEventTap)
        }
        return true
    }
}
