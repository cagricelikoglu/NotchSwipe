import CoreGraphics
import Testing
@testable import NotchSwipeCore

@Suite("GestureStateMachine Tests")
struct GestureStateMachineTests {
    @Test("Window-drag collision guard rejects entry while button pressed")
    func windowDragCollisionGuardRejectsEnteredWhileButtonPressed() {
        let sm = GestureStateMachine()
        #expect(!sm.mouseEntered(pressedMouseButtons: 1))
        #expect(sm.phase == .idle)

        #expect(sm.mouseEntered(pressedMouseButtons: 0))
        #expect(sm.phase == .hovering)
    }

    @Test("Mouse exited resets to idle when not pressing")
    func mouseExitedResetsToIdleWhenNotPressing() {
        let sm = GestureStateMachine()
        sm.mouseEntered(pressedMouseButtons: 0)
        #expect(sm.phase == .hovering)
        sm.mouseExited()
        #expect(sm.phase == .idle)
    }

    @Test("Mouse exited ignored while pressing, then resets after release outside")
    func mouseExitedIgnoredWhilePressingThenResetsAfterReleaseOutside() {
        let sm = GestureStateMachine()
        sm.mouseDown(at: CGPoint(x: 100, y: 20), timestamp: 1.0)
        sm.mouseExited()
        #expect(sm.phase == .pressed)

        _ = sm.mouseUp(at: CGPoint(x: 200, y: 20), timestamp: 1.1)
        #expect(sm.phase == .hovering)

        sm.mouseExited()
        #expect(sm.phase == .idle)
    }

    @Test("Swipe left and right fires on mouseUp using natural trackpad direction")
    func swipeLeftAndRightNaturalDirection() {
        let sm = GestureStateMachine(isInverted: false)

        sm.mouseDown(at: CGPoint(x: 100, y: 20), timestamp: 1.0)
        #expect(sm.mouseDragged(to: CGPoint(x: 50, y: 20)) == .none) // dx = -50
        #expect(sm.mouseUp(at: CGPoint(x: 50, y: 20), timestamp: 1.1) == .switchSpace(.right))

        sm.mouseDown(at: CGPoint(x: 100, y: 20), timestamp: 2.0)
        #expect(sm.mouseDragged(to: CGPoint(x: 150, y: 20)) == .none) // dx = +50
        #expect(sm.mouseUp(at: CGPoint(x: 150, y: 20), timestamp: 2.1) == .switchSpace(.left))
    }

    @Test("Swipe respects inverted direction on mouseUp")
    func swipeInvertedDirection() {
        let sm = GestureStateMachine(isInverted: true)

        sm.mouseDown(at: CGPoint(x: 100, y: 20), timestamp: 1.0)
        #expect(sm.mouseDragged(to: CGPoint(x: 50, y: 20)) == .none)
        #expect(sm.mouseUp(at: CGPoint(x: 50, y: 20), timestamp: 1.1) == .switchSpace(.left))

        sm.mouseDown(at: CGPoint(x: 100, y: 20), timestamp: 2.0)
        #expect(sm.mouseDragged(to: CGPoint(x: 150, y: 20)) == .none)
        #expect(sm.mouseUp(at: CGPoint(x: 150, y: 20), timestamp: 2.1) == .switchSpace(.right))
    }

    @Test("Release below drag threshold does not switch Space")
    func releaseBelowThresholdDoesNotSwitch() {
        let sm = GestureStateMachine()
        sm.mouseDown(at: CGPoint(x: 100, y: 20), timestamp: 1.0)
        #expect(sm.mouseDragged(to: CGPoint(x: 128, y: 20)) == .none) // dx = +28 (< 38)
        #expect(sm.mouseUp(at: CGPoint(x: 128, y: 20), timestamp: 1.1) == .none)
    }

    @Test("Computes Apple rubber-band stretch and progress")
    func rubberBandStretchAndProgress() {
        let config = GestureConfiguration(dragTriggerThreshold: 34.0, maxElasticStretch: 46.0)
        let sm = GestureStateMachine(configuration: config)
        sm.mouseDown(at: CGPoint(x: 100, y: 20), timestamp: 1.0)

        let action = sm.mouseDragged(to: CGPoint(x: 117, y: 20)) // dx = +17
        #expect(action == .none)

        if case let .dragging(stretchX, progress) = sm.phase {
            let expectedStretch: CGFloat = (17.0 * 78.0 * 0.65) / (78.0 + 0.65 * 17.0)
            #expect(abs(stretchX - expectedStretch) < 0.001)
            #expect(abs(progress - 0.5) < 0.001)
        } else {
            Issue.record("Expected dragging phase, got \(sm.phase)")
        }
    }

    @Test("Horizontal swipe succeeds even when cursor drifts far below the menu bar")
    func diagonalAndFullScreenHorizontalDragSwitchesSpace() {
        let sm = GestureStateMachine(isInverted: false)
        sm.mouseDown(at: CGPoint(x: 100, y: 16), timestamp: 1.0)

        // Cursor drops 260pt down into the screen while dragging horizontally
        #expect(sm.mouseDragged(to: CGPoint(x: 120, y: 140)) == .none)
        if case .dragging = sm.phase {
            // Expected
        } else {
            Issue.record("Expected dragging phase despite vertical drift, got \(sm.phase)")
        }

        #expect(sm.mouseDragged(to: CGPoint(x: 190, y: 276)) == .none)
        #expect(sm.mouseUp(at: CGPoint(x: 190, y: 276), timestamp: 1.2) == .switchSpace(.left))
    }

    @Test("Pure vertical pull with negligible horizontal movement triggers neither tap nor Space switch")
    func pureVerticalPullDoesNotTriggerAction() {
        let sm = GestureStateMachine()
        sm.mouseDown(at: CGPoint(x: 100, y: 16), timestamp: 1.0)

        #expect(sm.mouseDragged(to: CGPoint(x: 103, y: 220)) == .none)
        #expect(sm.phase == .pressed)
        #expect(sm.mouseUp(at: CGPoint(x: 103, y: 220), timestamp: 1.2) == .none)
    }

    @Test("Click jitter inside deadzone and double-click timing")
    func clickJitterInsideDeadzoneAndDoubleClickTiming() {
        let sm = GestureStateMachine()

        // First click with small jitter (distance = 5 <= 6)
        sm.mouseDown(at: CGPoint(x: 100, y: 20), timestamp: 1.00)
        #expect(sm.mouseDragged(to: CGPoint(x: 103, y: 24)) == .none)
        #expect(sm.phase == .pressed)
        #expect(sm.mouseUp(at: CGPoint(x: 103, y: 24), timestamp: 1.05) == .tapFeedback)

        // Second click within 0.35s triggers Mission Control
        sm.mouseDown(at: CGPoint(x: 100, y: 20), timestamp: 1.25)
        #expect(sm.mouseUp(at: CGPoint(x: 102, y: 20), timestamp: 1.30) == .triggerMissionControl)

        // Third click immediately after Mission Control starts fresh tap cycle
        sm.mouseDown(at: CGPoint(x: 100, y: 20), timestamp: 1.40)
        #expect(sm.mouseUp(at: CGPoint(x: 100, y: 20), timestamp: 1.45) == .tapFeedback)

        // Slow click outside doubleClickInterval is just a tap
        sm.mouseDown(at: CGPoint(x: 100, y: 20), timestamp: 2.00)
        #expect(sm.mouseUp(at: CGPoint(x: 100, y: 20), timestamp: 2.05) == .tapFeedback)
    }

    @Test("Movement outside deadzone does not emit tap feedback")
    func movementOutsideDeadzoneDoesNotEmitTapFeedback() {
        let sm = GestureStateMachine()
        sm.mouseDown(at: CGPoint(x: 100, y: 20), timestamp: 1.0)
        #expect(sm.mouseDragged(to: CGPoint(x: 112, y: 20)) == .none) // dx = 12 (>6, <38)
        #expect(sm.mouseUp(at: CGPoint(x: 112, y: 20), timestamp: 1.1) == .none)
    }

    @Test("Fast horizontal flick without intermediate drag still switches Space")
    func fastHorizontalFlickTriggersSwitchSpace() {
        let sm = GestureStateMachine(isInverted: false)
        sm.mouseDown(at: CGPoint(x: 100, y: 20), timestamp: 1.0)
        #expect(sm.mouseUp(at: CGPoint(x: 150, y: 24), timestamp: 1.04) == .switchSpace(.left))

        sm.mouseDown(at: CGPoint(x: 100, y: 20), timestamp: 2.0)
        #expect(sm.mouseUp(at: CGPoint(x: 50, y: 22), timestamp: 2.04) == .switchSpace(.right))
    }
}
