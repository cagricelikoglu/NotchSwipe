import Foundation
import Testing
@testable import NotchSwipeCore

@MainActor
struct PreferencesStoreTests {
    @Test
    func hasPromptedForAccessibilityDefaultsToFalseAndPersists() {
        let suiteName = "io.github.notchswipe.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = PreferencesStore(defaults: defaults)
        #expect(store.hasPromptedForAccessibility == false)

        var changeCount = 0
        store.onChange = { changeCount += 1 }

        store.hasPromptedForAccessibility = true
        #expect(store.hasPromptedForAccessibility == true)
        #expect(changeCount == 0)

        let reloaded = PreferencesStore(defaults: defaults)
        #expect(reloaded.hasPromptedForAccessibility == true)
    }

    @Test
    func defaultPreferencesPersistAndNotifyOnActualChanges() {
        let suiteName = "io.github.notchswipe.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = PreferencesStore(defaults: defaults)
        #expect(store.isEnabled == true)
        #expect(store.invertSwipeDirection == false)
        #expect(store.pauseInFullScreen == true)

        var changeCount = 0
        store.onChange = { changeCount += 1 }

        // Setting the same value should not trigger onChange
        store.isEnabled = true
        store.invertSwipeDirection = false
        store.pauseInFullScreen = true
        #expect(changeCount == 0)

        store.isEnabled = false
        store.invertSwipeDirection = true
        store.pauseInFullScreen = false
        #expect(changeCount == 3)

        let reloaded = PreferencesStore(defaults: defaults)
        #expect(reloaded.isEnabled == false)
        #expect(reloaded.invertSwipeDirection == true)
        #expect(reloaded.pauseInFullScreen == false)
    }
}
