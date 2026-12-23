import AppKit
import CoreGraphics
import Foundation
import Testing
@testable import NotchSwipeCore

struct SystemActionDispatcherTests {
    @Test
    func defaultControlLeftSequence() {
        let sequence = SystemActionDispatcher.buildKeyEventSequence(
            for: SymbolicHotKeyReader.defaultMoveLeft
        )

        #expect(sequence == [
            SyntheticKeyEvent(keyCode: 59, kind: .flagsChanged, keyDown: true, flags: .maskControl),
            SyntheticKeyEvent(keyCode: 123, kind: .keyDown, keyDown: true, flags: [.maskControl, .maskSecondaryFn]),
            SyntheticKeyEvent(keyCode: 123, kind: .keyUp, keyDown: false, flags: [.maskControl, .maskSecondaryFn]),
            SyntheticKeyEvent(keyCode: 59, kind: .flagsChanged, keyDown: false, flags: [])
        ])

        for event in sequence {
            #expect(!event.flags.contains(.maskNumericPad))
        }
    }

    @Test
    func defaultControlRightSequence() {
        let sequence = SystemActionDispatcher.buildKeyEventSequence(
            for: SymbolicHotKeyReader.defaultMoveRight
        )

        #expect(sequence == [
            SyntheticKeyEvent(keyCode: 59, kind: .flagsChanged, keyDown: true, flags: .maskControl),
            SyntheticKeyEvent(keyCode: 124, kind: .keyDown, keyDown: true, flags: [.maskControl, .maskSecondaryFn]),
            SyntheticKeyEvent(keyCode: 124, kind: .keyUp, keyDown: false, flags: [.maskControl, .maskSecondaryFn]),
            SyntheticKeyEvent(keyCode: 59, kind: .flagsChanged, keyDown: false, flags: [])
        ])

        for event in sequence {
            #expect(!event.flags.contains(.maskNumericPad))
        }
    }

    @Test
    func multiModifierCustomShortcutSequence() {
        let binding = HotKeyBinding(
            keyCode: 18, // '1'
            modifiers: [.maskControl, .maskAlternate, .maskNumericPad],
            isEnabled: true
        )

        let sequence = SystemActionDispatcher.buildKeyEventSequence(for: binding)

        #expect(sequence == [
            SyntheticKeyEvent(keyCode: 59, kind: .flagsChanged, keyDown: true, flags: .maskControl),
            SyntheticKeyEvent(keyCode: 58, kind: .flagsChanged, keyDown: true, flags: [.maskControl, .maskAlternate]),
            SyntheticKeyEvent(keyCode: 18, kind: .keyDown, keyDown: true, flags: [.maskControl, .maskAlternate]),
            SyntheticKeyEvent(keyCode: 18, kind: .keyUp, keyDown: false, flags: [.maskControl, .maskAlternate]),
            SyntheticKeyEvent(keyCode: 58, kind: .flagsChanged, keyDown: false, flags: .maskControl),
            SyntheticKeyEvent(keyCode: 59, kind: .flagsChanged, keyDown: false, flags: [])
        ])

        for event in sequence {
            #expect(!event.flags.contains(.maskNumericPad))
        }
    }

    @Test
    func dockSwipeRightSequenceIsSmoothAndHumanPaced() {
        let sequence = SystemActionDispatcher.buildDockSwipeSequence(for: .right, style: .switchSpace)

        #expect(sequence.count >= 12)
        #expect(sequence.first?.phase == 1)
        #expect(sequence.first?.delay == 0)
        #expect(sequence.first?.velocity == 0)
        #expect(sequence.last?.phase == 4)

        let changedSteps = sequence.dropFirst().dropLast()
        #expect(changedSteps.allSatisfy { $0.phase == 2 })

        var previousProgress = -Double.infinity
        var previousDelay = -Double.infinity
        for step in sequence {
            #expect(step.delay > previousDelay)
            #expect(step.progress >= previousProgress)
            previousDelay = step.delay
            previousProgress = step.progress
        }

        let finalStep = try! #require(sequence.last)
        #expect(finalStep.progress > 0.50 && finalStep.progress < 0.75)
        #expect(finalStep.velocity > 0 && finalStep.velocity < 6.0)
        #expect(finalStep.delay >= 0.10 && finalStep.delay <= 0.25)
    }

    @Test
    func dockSwipeLeftSequenceMirrorsRightSequence() {
        let right = SystemActionDispatcher.buildDockSwipeSequence(for: .right, style: .switchSpace)
        let left = SystemActionDispatcher.buildDockSwipeSequence(for: .left, style: .switchSpace)

        #expect(left.count == right.count)
        for (l, r) in zip(left, right) {
            #expect(l.phase == r.phase)
            #expect(l.delay == r.delay)
            #expect(l.progress == -r.progress)
            #expect(l.velocity == -r.velocity)
        }
    }

    @Test
    func dockSwipeBoundaryPeekIsSubtleAndZeroVelocityOnRelease() {
        for direction in [SpaceDirection.left, SpaceDirection.right] {
            let sign: Double = (direction == .right) ? 1.0 : -1.0
            let sequence = SystemActionDispatcher.buildDockSwipeSequence(for: direction, style: .boundaryPeek)

            #expect(sequence.count >= 8)
            #expect(sequence.first?.phase == 1)
            #expect(sequence.last?.phase == 4)

            let finalStep = try! #require(sequence.last)
            #expect(abs(finalStep.progress) > 0.04 && abs(finalStep.progress) <= 0.12)
            #expect(finalStep.progress * sign > 0)
            #expect(finalStep.velocity == 0)
            #expect(finalStep.delay >= 0.08 && finalStep.delay <= 0.18)
        }
    }

    @Test
    func spaceBoundaryDetectorEvaluatesEdgesAndMiddle() {
        let displays: [[String: Any]] = [
            [
                "Display Identifier": "DISPLAY-UUID-1",
                "Current Space": ["id64": NSNumber(value: 101)],
                "Spaces": [
                    ["id64": NSNumber(value: 101)],
                    ["id64": NSNumber(value: 102)],
                    ["id64": NSNumber(value: 103)]
                ]
            ]
        ]

        #expect(SpaceBoundaryDetector.evaluateBoundaryState(for: .left, inManagedDisplaySpaces: displays, preferredDisplayUUID: "DISPLAY-UUID-1") == .boundary)
        #expect(SpaceBoundaryDetector.evaluateBoundaryState(for: .right, inManagedDisplaySpaces: displays, preferredDisplayUUID: "DISPLAY-UUID-1") == .hasAdjacentSpace)

        let middleDisplays: [[String: Any]] = [
            [
                "Display Identifier": "Main",
                "Current Space": ["id64": NSNumber(value: 102)],
                "Spaces": [
                    ["id64": NSNumber(value: 101)],
                    ["id64": NSNumber(value: 102)],
                    ["id64": NSNumber(value: 103)]
                ]
            ]
        ]
        #expect(SpaceBoundaryDetector.evaluateBoundaryState(for: .left, inManagedDisplaySpaces: middleDisplays) == .hasAdjacentSpace)
        #expect(SpaceBoundaryDetector.evaluateBoundaryState(for: .right, inManagedDisplaySpaces: middleDisplays) == .hasAdjacentSpace)

        let rightEdgeDisplays: [[String: Any]] = [
            [
                "Display Identifier": "Main",
                "Current Space": ["id64": NSNumber(value: 103)],
                "Spaces": [
                    ["id64": NSNumber(value: 101)],
                    ["id64": NSNumber(value: 102)],
                    ["id64": NSNumber(value: 103)]
                ]
            ]
        ]
        #expect(SpaceBoundaryDetector.evaluateBoundaryState(for: .left, inManagedDisplaySpaces: rightEdgeDisplays) == .hasAdjacentSpace)
        #expect(SpaceBoundaryDetector.evaluateBoundaryState(for: .right, inManagedDisplaySpaces: rightEdgeDisplays) == .boundary)

        let singleSpaceDisplays: [[String: Any]] = [
            [
                "Display Identifier": "Main",
                "Current Space": ["id64": NSNumber(value: 101)],
                "Spaces": [["id64": NSNumber(value: 101)]]
            ]
        ]
        #expect(SpaceBoundaryDetector.evaluateBoundaryState(for: .left, inManagedDisplaySpaces: singleSpaceDisplays) == .boundary)
        #expect(SpaceBoundaryDetector.evaluateBoundaryState(for: .right, inManagedDisplaySpaces: singleSpaceDisplays) == .boundary)

        #expect(SpaceBoundaryDetector.evaluateBoundaryState(for: .left, inManagedDisplaySpaces: []) == .unknown)
        #expect(SpaceBoundaryDetector.evaluateCurrentSpaceID(inManagedDisplaySpaces: displays, preferredDisplayUUID: "DISPLAY-UUID-1") == 101)
        #expect(SpaceBoundaryDetector.evaluateCurrentSpaceID(inManagedDisplaySpaces: middleDisplays) == 102)
    }

    @Test
    @MainActor
    func missionControlClickGuardConvertsGlobalAndLocalCoordinates() {
        let appKitNotch = CGRect(x: 650, y: 950, width: 212, height: 32)
        let appKitOverlay = CGRect(x: 574, y: 928, width: 364, height: 54)

        let cgNotch = MissionControlClickGuard.cgRect(fromAppKitNotchRect: appKitNotch, primaryScreenHeight: 982)
        #expect(cgNotch == CGRect(x: 650, y: 0, width: 212, height: 32))

        let cgOrigin = MissionControlClickGuard.cgOverlayOrigin(fromAppKitOverlayFrame: appKitOverlay, primaryScreenHeight: 982)
        #expect(cgOrigin == CGPoint(x: 574, y: 0))

        let cgClickCenter = CGPoint(x: 756, y: 16)
        let localPoint = MissionControlClickGuard.flippedLocalPoint(fromCGPoint: cgClickCenter, cgOverlayOrigin: cgOrigin)
        #expect(localPoint == CGPoint(x: 182, y: 16))
    }

    @Test
    @MainActor
    func missionControlClickGuardNotifiesCancellationWhenTapDisabledMidPress() {
        let clickGuard = MissionControlClickGuard(trustProvider: { true })
        let geometry = NotchGeometry(
            notchRect: CGRect(x: 650, y: 950, width: 212, height: 32),
            overlayFrame: CGRect(x: 574, y: 928, width: 364, height: 54),
            localNotchRect: CGRect(x: 76, y: 22, width: 212, height: 32)
        )
        clickGuard.updateNotchGeometry(geometry)

        var downCount = 0
        var cancelCount = 0
        clickGuard.onPointerDown = { _, _ in downCount += 1 }
        clickGuard.onPointerCancelled = { cancelCount += 1 }

        // Simulate press inside notch, then tap disabled by timeout
        let primaryHeight = NSScreen.screens.first?.frame.height ?? geometry.overlayFrame.maxY
        let cgNotch = MissionControlClickGuard.cgRect(
            fromAppKitNotchRect: geometry.notchRect,
            primaryScreenHeight: primaryHeight
        )
        let pressPoint = CGPoint(x: cgNotch.midX, y: cgNotch.midY)

        #expect(clickGuard.shouldSwallowEvent(type: .leftMouseDown, location: pressPoint) == true)
        #expect(downCount == 1)
        #expect(cancelCount == 0)

        #expect(clickGuard.shouldSwallowEvent(type: .tapDisabledByTimeout, location: pressPoint) == false)
        #expect(cancelCount == 1)

        // Subsequent drag after cancellation should not be swallowed
        #expect(clickGuard.shouldSwallowEvent(type: .leftMouseDragged, location: pressPoint) == false)
    }

    @Test
    @MainActor
    func accessibilityManagerCannotRelaunchOutsideAppBundle() {
        let manager = AccessibilityManager()
        #expect(manager.canRelaunch == false)
        #expect(manager.wasRelaunchedForPermission == false)
    }
}
