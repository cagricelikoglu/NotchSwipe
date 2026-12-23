import Foundation

@MainActor
public final class PreferencesStore {
    public enum Keys {
        public static let isEnabled = "io.github.notchswipe.isEnabled"
        public static let invertSwipeDirection = "io.github.notchswipe.invertSwipeDirection"
        public static let pauseInFullScreen = "io.github.notchswipe.pauseInFullScreen"
        public static let hasPromptedForAccessibility = "io.github.notchswipe.hasPromptedForAccessibility"
    }

    private let defaults: UserDefaults

    public var onChange: (() -> Void)?

    public var isEnabled: Bool {
        get {
            defaults.object(forKey: Keys.isEnabled) as? Bool ?? true
        }
        set {
            guard isEnabled != newValue else { return }
            defaults.set(newValue, forKey: Keys.isEnabled)
            onChange?()
        }
    }

    public var invertSwipeDirection: Bool {
        get {
            defaults.object(forKey: Keys.invertSwipeDirection) as? Bool ?? false
        }
        set {
            guard invertSwipeDirection != newValue else { return }
            defaults.set(newValue, forKey: Keys.invertSwipeDirection)
            onChange?()
        }
    }

    public var pauseInFullScreen: Bool {
        get {
            defaults.object(forKey: Keys.pauseInFullScreen) as? Bool ?? true
        }
        set {
            guard pauseInFullScreen != newValue else { return }
            defaults.set(newValue, forKey: Keys.pauseInFullScreen)
            onChange?()
        }
    }

    public var hasPromptedForAccessibility: Bool {
        get {
            defaults.bool(forKey: Keys.hasPromptedForAccessibility)
        }
        set {
            defaults.set(newValue, forKey: Keys.hasPromptedForAccessibility)
        }
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }
}
