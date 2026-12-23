import CoreGraphics
import Foundation

public enum SpaceDirection: Equatable, Sendable {
    case left
    case right
}

public enum GestureAction: Equatable, Sendable {
    case none
    case tapFeedback
    case triggerMissionControl
    case switchSpace(SpaceDirection)
}

public enum GesturePhase: Equatable, Sendable {
    case idle
    case hovering
    case pressed
    case dragging(stretchX: CGFloat, progress: CGFloat)
    case cancelled
}

public struct GestureConfiguration: Equatable, Sendable {
    public let clickDeadzone: CGFloat
    public let dragTriggerThreshold: CGFloat
    public let maxElasticStretch: CGFloat
    public let verticalCancelDistance: CGFloat
    public let doubleClickInterval: TimeInterval

    public init(
        clickDeadzone: CGFloat = 6.0,
        dragTriggerThreshold: CGFloat = 34.0,
        maxElasticStretch: CGFloat = 46.0,
        verticalCancelDistance: CGFloat = 42.0,
        doubleClickInterval: TimeInterval = 0.35
    ) {
        self.clickDeadzone = clickDeadzone
        self.dragTriggerThreshold = dragTriggerThreshold
        self.maxElasticStretch = maxElasticStretch
        self.verticalCancelDistance = verticalCancelDistance
        self.doubleClickInterval = doubleClickInterval
    }
}

public final class GestureStateMachine {
    public let configuration: GestureConfiguration
    public var isInverted: Bool
    public private(set) var phase: GesturePhase = .idle

    private var startPoint: CGPoint = .zero
    private var lastTapTimestamp: TimeInterval?

    public init(
        configuration: GestureConfiguration = GestureConfiguration(),
        isInverted: Bool = false
    ) {
        self.configuration = configuration
        self.isInverted = isInverted
    }

    @discardableResult
    public func mouseEntered(pressedMouseButtons: Int) -> Bool {
        if pressedMouseButtons != 0 {
            return false
        }
        if case .idle = phase {
            phase = .hovering
        } else if case .cancelled = phase {
            phase = .hovering
        }
        return true
    }

    public func mouseExited() {
        switch phase {
        case .pressed, .dragging:
            return
        case .idle, .hovering, .cancelled:
            phase = .idle
        }
    }

    public func mouseDown(at point: CGPoint, timestamp: TimeInterval) {
        startPoint = point
        phase = .pressed
    }

    public func mouseDragged(to point: CGPoint) -> GestureAction {
        switch phase {
        case .pressed, .dragging:
            break
        case .idle, .hovering, .cancelled:
            return .none
        }

        let dx = point.x - startPoint.x

        if abs(dx) <= configuration.clickDeadzone {
            phase = .pressed
            return .none
        }

        let sign: CGFloat = dx < 0 ? -1 : 1
        let c: CGFloat = 0.65
        let dim: CGFloat = 78.0
        let absDX = abs(dx)
        let stretchX = sign * (absDX * dim * c) / (dim + c * absDX)
        let progress = min(1.0, absDX / configuration.dragTriggerThreshold)

        phase = .dragging(stretchX: stretchX, progress: progress)
        return .none
    }

    public func mouseUp(at point: CGPoint, timestamp: TimeInterval) -> GestureAction {
        let wasActivePress: Bool
        switch phase {
        case .dragging, .pressed:
            wasActivePress = true
        case .idle, .hovering, .cancelled:
            wasActivePress = false
        }

        let dx = point.x - startPoint.x
        let dy = point.y - startPoint.y
        let distance = hypot(dx, dy)

        if case .idle = phase {
            phase = .idle
        } else {
            phase = .hovering
        }

        if wasActivePress && abs(dx) >= configuration.dragTriggerThreshold {
            let direction: SpaceDirection
            if dx < 0 {
                direction = isInverted ? .left : .right
            } else {
                direction = isInverted ? .right : .left
            }
            return .switchSpace(direction)
        }

        guard wasActivePress, distance <= configuration.clickDeadzone else {
            return .none
        }

        if let last = lastTapTimestamp,
           timestamp >= last,
           timestamp - last <= configuration.doubleClickInterval {
            lastTapTimestamp = nil
            return .triggerMissionControl
        }

        lastTapTimestamp = timestamp
        return .tapFeedback
    }

    public func reset() {
        phase = .idle
        startPoint = .zero
        lastTapTimestamp = nil
    }
}
