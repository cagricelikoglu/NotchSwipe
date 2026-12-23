import Foundation
import Testing
@testable import NotchSwipeCore

@MainActor
@Suite("SpaceTransitionMonitor Tests")
struct SpaceTransitionMonitorTests {
    @Test("Horizontal DockSwipe activates transition immediately and settles after gesture ends")
    func horizontalDockSwipeLifecycle() async throws {
        let monitor = SpaceTransitionMonitor(
            gestureSettleDuration: 0.05,
            spaceChangeSettleDuration: 0.05,
            programmaticSettleDuration: 0.05,
            gestureWatchdogDuration: 0.5
        )
        var states: [Bool] = []
        monitor.onTransitionStateChange = { states.append($0) }

        // Horizontal DockSwipe began & changed
        monitor.handleDockSwipeEvent(hidType: 23, motion: 1, phase: 1, progress: 0.01)
        monitor.handleDockSwipeEvent(hidType: 23, motion: 1, phase: 2, progress: 0.35)
        #expect(monitor.isTransitionActive)
        #expect(states == [true])

        // Gesture ended -> stays active while macOS finishes sliding, then settles
        monitor.handleDockSwipeEvent(hidType: 23, motion: 1, phase: 4, progress: 0.60)
        #expect(monitor.isTransitionActive)

        try await Task.sleep(for: .milliseconds(120))
        #expect(!monitor.isTransitionActive)
        #expect(states == [true, false])
    }

    @Test("Vertical DockSwipe does not activate horizontal space transition")
    func verticalDockSwipeIsIgnored() {
        let monitor = SpaceTransitionMonitor()
        monitor.handleDockSwipeEvent(hidType: 23, motion: 2, phase: 1, progress: 0.0)
        monitor.handleDockSwipeEvent(hidType: 23, motion: 2, phase: 2, progress: 0.25)
        #expect(!monitor.isTransitionActive)
    }

    @Test("Active space change notification and programmatic switch activate and settle")
    func spaceChangeAndProgrammaticSwitch() async throws {
        let monitor = SpaceTransitionMonitor(
            gestureSettleDuration: 0.05,
            spaceChangeSettleDuration: 0.05,
            programmaticSettleDuration: 0.05,
            gestureWatchdogDuration: 0.5
        )

        monitor.handleActiveSpaceDidChange()
        #expect(monitor.isTransitionActive)
        try await Task.sleep(for: .milliseconds(120))
        #expect(!monitor.isTransitionActive)

        monitor.notifyProgrammaticSpaceSwitch()
        #expect(monitor.isTransitionActive)
        try await Task.sleep(for: .milliseconds(120))
        #expect(!monitor.isTransitionActive)
    }

    @Test("reenableTapIfNeeded calls onTrustRevoked asynchronously when accessibility trust is lost")
    func reenableTapNotifiesWhenTrustRevoked() async throws {
        var revokedCalled = false
        let monitor = SpaceTransitionMonitor(trustProvider: { false })
        monitor.onTrustRevoked = { revokedCalled = true }

        monitor.reenableTapIfNeeded(reason: .tapDisabledByTimeout)
        #expect(!revokedCalled)

        try await Task.sleep(for: .milliseconds(30))
        #expect(revokedCalled)
    }

    @Test("reenableTapIfNeeded trips circuit breaker on repeated timeouts and stops on tapDisabledByUserInput")
    func reenableTapCircuitBreakerAndUserInput() async throws {
        var now: TimeInterval = 50.0
        var revokedCount = 0
        let monitor = SpaceTransitionMonitor(
            trustProvider: { true },
            nowProvider: { now },
            maxDisablesInWindow: 2,
            disableWindowDuration: 2.0
        )
        monitor.onTrustRevoked = { revokedCount += 1 }

        monitor.reenableTapIfNeeded(reason: .tapDisabledByTimeout)
        try await Task.sleep(for: .milliseconds(30))
        #expect(revokedCount == 0)

        now = 50.5
        monitor.reenableTapIfNeeded(reason: .tapDisabledByTimeout)
        #expect(revokedCount == 0)
        try await Task.sleep(for: .milliseconds(30))
        #expect(revokedCount == 1)

        // Separate monitor for tapDisabledByUserInput
        var userInputRevoked = false
        let userInputMonitor = SpaceTransitionMonitor(trustProvider: { true })
        userInputMonitor.onTrustRevoked = { userInputRevoked = true }

        userInputMonitor.reenableTapIfNeeded(reason: .tapDisabledByUserInput)
        #expect(!userInputRevoked)
        try await Task.sleep(for: .milliseconds(30))
        #expect(userInputRevoked)
    }
}
