import CoreGraphics
import Testing
@testable import NotchSwipeCore

@Suite("SymbolicHotKeyReader Tests")
struct SymbolicHotKeyReaderTests {
    @Test("Missing key returns default binding")
    func missingKeyReturnsDefaultBinding() {
        let binding = SymbolicHotKeyReader.parse(
            dictionary: [:],
            keyID: SymbolicHotKeyID.moveLeftSpace,
            defaultBinding: SymbolicHotKeyReader.defaultMoveLeft
        )
        #expect(binding == SymbolicHotKeyReader.defaultMoveLeft)
    }

    @Test("Parses custom key code and modifiers")
    func customKeyCodeAndModifiers() {
        let customMask = CGEventFlags.maskControl.union(.maskAlternate).rawValue
        let dict: [String: Any] = [
            SymbolicHotKeyID.moveRightSpace: [
                "enabled": true,
                "value": [
                    "parameters": [65535, 30, Int(customMask)]
                ]
            ]
        ]

        let binding = SymbolicHotKeyReader.parse(
            dictionary: dict,
            keyID: SymbolicHotKeyID.moveRightSpace,
            defaultBinding: SymbolicHotKeyReader.defaultMoveRight
        )

        #expect(binding.isEnabled)
        #expect(binding.keyCode == 30)
        #expect(binding.modifiers == CGEventFlags(rawValue: customMask))
    }

    @Test("Disabled shortcut returns disabled binding")
    func disabledShortcutReturnsDisabledBinding() {
        let customMask = CGEventFlags.maskCommand.rawValue
        let dict: [String: Any] = [
            SymbolicHotKeyID.moveLeftSpace: [
                "enabled": false,
                "value": [
                    "parameters": [65535, 123, Int(customMask)]
                ]
            ]
        ]

        let binding = SymbolicHotKeyReader.parse(
            dictionary: dict,
            keyID: SymbolicHotKeyID.moveLeftSpace,
            defaultBinding: SymbolicHotKeyReader.defaultMoveLeft
        )

        #expect(!binding.isEnabled)
        #expect(binding.keyCode == 123)
        #expect(binding.modifiers == .maskCommand)
    }

    @Test("Malformed value falls back to default key code and modifiers")
    func malformedValueFallsBackToDefaultKeyCodeAndModifiers() {
        let dict: [String: Any] = [
            SymbolicHotKeyID.moveRightSpace: [
                "enabled": false,
                "value": [
                    "parameters": [65535]
                ]
            ]
        ]

        let binding = SymbolicHotKeyReader.parse(
            dictionary: dict,
            keyID: SymbolicHotKeyID.moveRightSpace,
            defaultBinding: SymbolicHotKeyReader.defaultMoveRight
        )

        #expect(!binding.isEnabled)
        #expect(binding.keyCode == SymbolicHotKeyReader.defaultMoveRight.keyCode)
        #expect(binding.modifiers == SymbolicHotKeyReader.defaultMoveRight.modifiers)
    }
}
