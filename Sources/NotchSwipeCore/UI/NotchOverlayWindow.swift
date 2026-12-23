import AppKit
import CoreGraphics
import Foundation

@MainActor
public final class NotchOverlayWindow: NSPanel {
    public let interactionView: NotchInteractionView

    public override var canBecomeKey: Bool { false }
    public override var canBecomeMain: Bool { false }

    public init(geometry: NotchGeometry) {
        self.interactionView = NotchInteractionView(
            frame: CGRect(origin: .zero, size: geometry.overlayFrame.size)
        )

        super.init(
            contentRect: geometry.overlayFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        canHide = false
        ignoresMouseEvents = false
        isMovable = false
        isMovableByWindowBackground = false
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)))
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]

        contentView = interactionView
        applyGeometry(geometry)
    }

    public func applyGeometry(_ geometry: NotchGeometry) {
        setFrame(geometry.overlayFrame, display: true)
        interactionView.frame = CGRect(origin: .zero, size: geometry.overlayFrame.size)
        interactionView.applyGeometry(geometry)
    }
}
