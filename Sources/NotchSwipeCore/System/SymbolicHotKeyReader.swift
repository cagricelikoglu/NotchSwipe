import CoreGraphics
import Foundation

public struct HotKeyBinding: Equatable, Sendable {
    public let keyCode: CGKeyCode
    public let modifiers: CGEventFlags
    public let isEnabled: Bool

    public init(keyCode: CGKeyCode, modifiers: CGEventFlags, isEnabled: Bool) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.isEnabled = isEnabled
    }
}

public enum SymbolicHotKeyID {
    public static let moveLeftSpace = "79"
    public static let moveRightSpace = "81"
}

public enum SymbolicHotKeyReader {
    public static let defaultMoveLeft = HotKeyBinding(
        keyCode: 123,
        modifiers: .maskControl,
        isEnabled: true
    )

    public static let defaultMoveRight = HotKeyBinding(
        keyCode: 124,
        modifiers: .maskControl,
        isEnabled: true
    )

    public static func defaultBinding(for direction: SpaceDirection) -> HotKeyBinding {
        switch direction {
        case .left:
            return defaultMoveLeft
        case .right:
            return defaultMoveRight
        }
    }

    public static func keyID(for direction: SpaceDirection) -> String {
        switch direction {
        case .left:
            return SymbolicHotKeyID.moveLeftSpace
        case .right:
            return SymbolicHotKeyID.moveRightSpace
        }
    }

    public static func binding(for direction: SpaceDirection) -> HotKeyBinding {
        CFPreferencesAppSynchronize("com.apple.symbolichotkeys" as CFString)
        let defaults = UserDefaults(suiteName: "com.apple.symbolichotkeys")
        let dictionary = defaults?.dictionary(forKey: "AppleSymbolicHotKeys") ?? [:]
        return parse(
            dictionary: dictionary,
            keyID: keyID(for: direction),
            defaultBinding: defaultBinding(for: direction)
        )
    }

    public static func parse(
        dictionary: [String: Any],
        keyID: String,
        defaultBinding: HotKeyBinding
    ) -> HotKeyBinding {
        guard let entry = dictionary[keyID] as? [String: Any] else {
            return defaultBinding
        }

        let isEnabled = (entry["enabled"] as? Bool) ?? defaultBinding.isEnabled

        guard let value = entry["value"] as? [String: Any],
              let parameters = value["parameters"] as? [Int],
              parameters.count >= 3,
              parameters[1] >= 0,
              parameters[1] <= Int(UInt16.max) else {
            return HotKeyBinding(
                keyCode: defaultBinding.keyCode,
                modifiers: defaultBinding.modifiers,
                isEnabled: isEnabled
            )
        }

        let keyCode = CGKeyCode(parameters[1])
        let standardModifiers: CGEventFlags = [
            .maskControl,
            .maskAlternate,
            .maskShift,
            .maskCommand,
            .maskSecondaryFn
        ]
        let modifiers = CGEventFlags(rawValue: UInt64(bitPattern: Int64(parameters[2])))
            .intersection(standardModifiers)

        return HotKeyBinding(
            keyCode: keyCode,
            modifiers: modifiers,
            isEnabled: isEnabled
        )
    }
}
