import AppKit
import Foundation

@MainActor
public final class NotchInteractionView: NSView {
    public let visualLayer = NotchVisualLayer()
    private let stateMachine: GestureStateMachine

    private var flippedNotchRect: CGRect = .zero
    private var notchTrackingArea: NSTrackingArea?

    public var isInverted: Bool {
        get { stateMachine.isInverted }
        set { stateMachine.isInverted = newValue }
    }

    public var onMissionControl: (() -> Void)?
    public var onSwitchSpace: ((SpaceDirection) -> Void)?

    public init(
        frame frameRect: NSRect,
        stateMachine: GestureStateMachine = GestureStateMachine()
    ) {
        self.stateMachine = stateMachine
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false
        layer?.addSublayer(visualLayer)
    }

    public required init?(coder: NSCoder) {
        self.stateMachine = GestureStateMachine()
        super.init(coder: coder)
        wantsLayer = true
        layer?.masksToBounds = false
        layer?.addSublayer(visualLayer)
    }

    public override var isFlipped: Bool {
        true
    }

    public func applyGeometry(_ geometry: NotchGeometry) {
        let size = geometry.overlayFrame.size
        // In flipped coordinates (y = 0 at top bezel), notch sits flush at y = 0.
        flippedNotchRect = CGRect(
            x: geometry.localNotchRect.minX,
            y: 0,
            width: geometry.localNotchRect.width,
            height: geometry.localNotchRect.height
        )
        visualLayer.configure(boundsSize: size, localNotchRect: flippedNotchRect)
        updateTrackingAreas()
    }

    public func resetVisualsAndState() {
        stateMachine.reset()
        visualLayer.stopAllAnimationsAndReset()
    }

    public override func hitTest(_ point: NSPoint) -> NSView? {
        let localPoint = convert(point, from: superview)
        guard flippedNotchRect.contains(localPoint) else {
            return nil
        }
        return self
    }

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = notchTrackingArea {
            removeTrackingArea(existing)
            notchTrackingArea = nil
        }
        guard !flippedNotchRect.isEmpty else { return }

        let area = NSTrackingArea(
            rect: flippedNotchRect,
            options: [.mouseEnteredAndExited, .activeAlways, .enabledDuringMouseDrag],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        notchTrackingArea = area
    }

    public override func mouseEntered(with event: NSEvent) {
        let accepted = stateMachine.mouseEntered(pressedMouseButtons: Int(NSEvent.pressedMouseButtons))
        if accepted {
            visualLayer.setHovering(true)
        }
    }

    public override func mouseExited(with event: NSEvent) {
        stateMachine.mouseExited()
        switch stateMachine.phase {
        case .pressed, .dragging:
            return
        case .idle, .hovering, .cancelled:
            visualLayer.setHovering(false)
        }
    }

    public override func mouseDown(with event: NSEvent) {
        let localPoint = convert(event.locationInWindow, from: nil)
        handlePointerDown(at: localPoint, timestamp: event.timestamp)
    }

    public override func mouseDragged(with event: NSEvent) {
        let localPoint = convert(event.locationInWindow, from: nil)
        handlePointerDragged(to: localPoint)
    }

    public override func mouseUp(with event: NSEvent) {
        let localPoint = convert(event.locationInWindow, from: nil)
        handlePointerUp(at: localPoint, timestamp: event.timestamp)
    }

    public func handlePointerDown(at localPoint: CGPoint, timestamp: TimeInterval) {
        stateMachine.mouseDown(at: localPoint, timestamp: timestamp)
        visualLayer.setPressed(true)
        visualLayer.setHovering(true)
    }

    public func handlePointerDragged(to localPoint: CGPoint) {
        _ = stateMachine.mouseDragged(to: localPoint)

        switch stateMachine.phase {
        case let .dragging(stretchX, progress):
            visualLayer.updateDrag(stretchX: stretchX, progress: progress)
        case .cancelled:
            visualLayer.springBack(recoilVelocity: 0, pulse: false)
        default:
            break
        }
    }

    public func handlePointerUp(at localPoint: CGPoint, timestamp: TimeInterval) {
        visualLayer.setPressed(false)
        let previousPhase = stateMachine.phase
        let action = stateMachine.mouseUp(at: localPoint, timestamp: timestamp)

        switch action {
        case .triggerMissionControl:
            visualLayer.triggerDoubleTapFeedback()
            onMissionControl?()
        case .tapFeedback:
            visualLayer.triggerTapBounce()
        case .switchSpace(let direction):
            onSwitchSpace?(direction)
            visualLayer.springBack(recoilVelocity: 0, pulse: true)
        case .none:
            if case .dragging = previousPhase {
                visualLayer.springBack(recoilVelocity: 0, pulse: false)
            }
        }

        if !flippedNotchRect.contains(localPoint) {
            stateMachine.mouseExited()
            visualLayer.setHovering(false)
        }
    }

    public func handlePointerCancelled() {
        visualLayer.setPressed(false)
        let wasDragging: Bool
        if case .dragging = stateMachine.phase {
            wasDragging = true
        } else {
            wasDragging = false
        }
        stateMachine.reset()
        if wasDragging {
            visualLayer.springBack(recoilVelocity: 0, pulse: false)
        }
        visualLayer.setHovering(false)
    }
}
