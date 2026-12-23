import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import QuartzCore

@MainActor
public final class MissionControlClickGuard {
    public var onPointerDown: ((CGPoint, TimeInterval) -> Void)?
    public var onPointerDragged: ((CGPoint) -> Void)?
    public var onPointerUp: ((CGPoint, TimeInterval) -> Void)?
    public var onPointerCancelled: (() -> Void)?
    public var onTrustRevoked: (() -> Void)?

    public private(set) var isRunning: Bool = false

    private let trustProvider: () -> Bool
    private let nowProvider: () -> TimeInterval
    private let maxDisablesInWindow: Int
    private let disableWindowDuration: TimeInterval
    private var recentDisableTimestamps: [TimeInterval] = []

    nonisolated(unsafe) private var eventTap: CFMachPort?
    nonisolated(unsafe) private var runLoopSource: CFRunLoopSource?

    private var cgNotchRect: CGRect = .zero
    private var cgOverlayOrigin: CGPoint = .zero
    private var isCapturingPress: Bool = false

    public var isTapEnabled: Bool {
        guard let tap = eventTap else { return false }
        return CFMachPortIsValid(tap) && CGEvent.tapIsEnabled(tap: tap)
    }

    public init(
        trustProvider: @escaping () -> Bool = { AXIsProcessTrusted() && CGPreflightPostEventAccess() },
        nowProvider: @escaping () -> TimeInterval = { CACurrentMediaTime() },
        maxDisablesInWindow: Int = 1,
        disableWindowDuration: TimeInterval = 2.0
    ) {
        self.trustProvider = trustProvider
        self.nowProvider = nowProvider
        self.maxDisablesInWindow = maxDisablesInWindow
        self.disableWindowDuration = disableWindowDuration
    }

    deinit {
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        if let tap = eventTap, CFMachPortIsValid(tap) {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
    }

    @discardableResult
    public func startIfNeeded() -> Bool {
        guard trustProvider() else {
            stop()
            return false
        }

        if let tap = eventTap {
            if CFMachPortIsValid(tap) {
                if !CGEvent.tapIsEnabled(tap: tap) {
                    CGEvent.tapEnable(tap: tap, enable: true)
                }
                isRunning = true
                return true
            }
            stop()
        }

        let mask: CGEventMask =
            (1 << CGEventType.leftMouseDown.rawValue) |
            (1 << CGEventType.leftMouseDragged.rawValue) |
            (1 << CGEventType.leftMouseUp.rawValue)

        let userInfo = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, refcon -> Unmanaged<CGEvent>? in
                guard let refcon else {
                    return Unmanaged.passUnretained(event)
                }
                let guardObj = Unmanaged<MissionControlClickGuard>.fromOpaque(refcon).takeUnretainedValue()
                let location = event.location
                let shouldSwallow = MainActor.assumeIsolated {
                    guardObj.shouldSwallowEvent(type: type, location: location)
                }
                return shouldSwallow ? nil : Unmanaged.passUnretained(event)
            },
            userInfo: userInfo
        ) else {
            isRunning = false
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        eventTap = tap
        runLoopSource = source
        isRunning = true
        return true
    }

    public func stop() {
        let wasCapturing = isCapturingPress
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = nil
        }
        if let tap = eventTap {
            if CFMachPortIsValid(tap) {
                CGEvent.tapEnable(tap: tap, enable: false)
                CFMachPortInvalidate(tap)
            }
            eventTap = nil
        }
        isCapturingPress = false
        isRunning = false
        if wasCapturing {
            onPointerCancelled?()
        }
    }

    public func updateNotchGeometry(_ geometry: NotchGeometry) {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? geometry.overlayFrame.maxY
        cgNotchRect = Self.cgRect(fromAppKitNotchRect: geometry.notchRect, primaryScreenHeight: primaryHeight)
        cgOverlayOrigin = Self.cgOverlayOrigin(fromAppKitOverlayFrame: geometry.overlayFrame, primaryScreenHeight: primaryHeight)
    }

    public static func cgRect(fromAppKitNotchRect notchRect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(
            x: notchRect.minX,
            y: primaryScreenHeight - notchRect.maxY,
            width: notchRect.width,
            height: notchRect.height
        )
    }

    public static func cgOverlayOrigin(fromAppKitOverlayFrame overlayFrame: CGRect, primaryScreenHeight: CGFloat) -> CGPoint {
        CGPoint(
            x: overlayFrame.minX,
            y: primaryScreenHeight - overlayFrame.maxY
        )
    }

    public static func flippedLocalPoint(fromCGPoint location: CGPoint, cgOverlayOrigin: CGPoint) -> CGPoint {
        CGPoint(
            x: location.x - cgOverlayOrigin.x,
            y: location.y - cgOverlayOrigin.y
        )
    }

    internal func shouldSwallowEvent(type: CGEventType, location: CGPoint) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            let now = nowProvider()
            recentDisableTimestamps = recentDisableTimestamps.filter { now - $0 <= disableWindowDuration }
            recentDisableTimestamps.append(now)

            let shouldStop = (type == .tapDisabledByUserInput)
                || recentDisableTimestamps.count >= maxDisablesInWindow
                || !trustProvider()

            if shouldStop {
                stop()
                DispatchQueue.main.async { [weak self] in
                    self?.onTrustRevoked?()
                }
                return false
            }

            if let tap = eventTap, CFMachPortIsValid(tap) {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            let wasCapturing = isCapturingPress
            isCapturingPress = false
            if wasCapturing {
                onPointerCancelled?()
            }
            return false
        }

        let now = nowProvider()

        switch type {
        case .leftMouseDown:
            guard !cgNotchRect.isEmpty, cgNotchRect.contains(location) else {
                isCapturingPress = false
                return false
            }

            isCapturingPress = true
            let localPoint = Self.flippedLocalPoint(fromCGPoint: location, cgOverlayOrigin: cgOverlayOrigin)
            onPointerDown?(localPoint, now)
            return true

        case .leftMouseDragged:
            guard isCapturingPress else {
                return false
            }
            let localPoint = Self.flippedLocalPoint(fromCGPoint: location, cgOverlayOrigin: cgOverlayOrigin)
            onPointerDragged?(localPoint)
            return true

        case .leftMouseUp:
            guard isCapturingPress else {
                return false
            }
            isCapturingPress = false
            let localPoint = Self.flippedLocalPoint(fromCGPoint: location, cgOverlayOrigin: cgOverlayOrigin)
            onPointerUp?(localPoint, now)
            return true

        default:
            return false
        }
    }
}
