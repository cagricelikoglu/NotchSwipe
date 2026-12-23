import Foundation
import Testing
@testable import NotchSwipeCore

@MainActor
private final class MockActionDispatcher: SystemActionDispatching {
    var missionControlCount = 0
    var switchedDirections: [SpaceDirection] = []
    var nextSwitchResult: SpaceSwitchResult = .succeeded

    func triggerMissionControl() {
        missionControlCount += 1
    }

    func switchSpace(_ direction: SpaceDirection) -> SpaceSwitchResult {
        switchedDirections.append(direction)
        return nextSwitchResult
    }
}

@MainActor
@Suite("NotchCoordinator Tests")
struct NotchCoordinatorTests {
    @Test("Disabling preferences transitions status to pausedByUser and notifies observer")
    func disablingPreferencesTransitionsToPausedByUser() {
        let suiteName = "io.github.notchswipe.coordinator.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let preferences = PreferencesStore(defaults: defaults)
        let accessibilityManager = AccessibilityManager()
        let dispatcher = MockActionDispatcher()
        let coordinator = NotchCoordinator(
            preferences: preferences,
            accessibilityManager: accessibilityManager,
            actionDispatcher: dispatcher
        )

        var observedStatuses: [RuntimeStatus] = []
        coordinator.onStatusChange = { observedStatuses.append($0) }

        preferences.isEnabled = false
        #expect(coordinator.status == .pausedByUser)
        #expect(observedStatuses.last == .pausedByUser)

        // Setting the same paused state again should not duplicate status notifications
        let countBefore = observedStatuses.count
        coordinator.refresh()
        #expect(observedStatuses.count == countBefore)
    }

    @Test("handleAccessibilityNotification tears down taps immediately without blocking")
    func accessibilityNotificationTearsDownTapsSafely() {
        let suiteName = "io.github.notchswipe.coordinator.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let preferences = PreferencesStore(defaults: defaults)
        let accessibilityManager = AccessibilityManager()
        let dispatcher = MockActionDispatcher()
        let coordinator = NotchCoordinator(
            preferences: preferences,
            accessibilityManager: accessibilityManager,
            actionDispatcher: dispatcher
        )

        coordinator.handleAccessibilityNotification()
        #expect(!coordinator.spaceTransitionMonitor.isTransitionActive)
    }

    @Test("Accessibility notifications on a stopped coordinator do not mutate status")
    func accessibilityEventsOnStoppedCoordinatorDoNotRefresh() {
        let suiteName = "io.github.notchswipe.coordinator.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let preferences = PreferencesStore(defaults: defaults)
        preferences.isEnabled = false
        let accessibilityManager = AccessibilityManager()
        let dispatcher = MockActionDispatcher()
        let coordinator = NotchCoordinator(
            preferences: preferences,
            accessibilityManager: accessibilityManager,
            actionDispatcher: dispatcher
        )

        var observedStatuses: [RuntimeStatus] = []
        coordinator.onStatusChange = { observedStatuses.append($0) }

        coordinator.handleAccessibilityNotification()
        coordinator.handleAccessibilityChanged()
        #expect(observedStatuses.isEmpty)
        #expect(coordinator.status == .noNotchDetected)
    }
}
