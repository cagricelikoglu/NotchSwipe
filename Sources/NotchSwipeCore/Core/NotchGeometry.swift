import AppKit
import CoreGraphics
import Foundation

public struct NotchScreenInfo: Equatable, Sendable {
    public let screenFrame: CGRect
    public let safeAreaTop: CGFloat
    public let auxiliaryTopLeft: CGRect?
    public let auxiliaryTopRight: CGRect?

    public init(
        screenFrame: CGRect,
        safeAreaTop: CGFloat,
        auxiliaryTopLeft: CGRect?,
        auxiliaryTopRight: CGRect?
    ) {
        self.screenFrame = screenFrame
        self.safeAreaTop = safeAreaTop
        self.auxiliaryTopLeft = auxiliaryTopLeft
        self.auxiliaryTopRight = auxiliaryTopRight
    }
}

public struct NotchGeometry: Equatable, Sendable {
    public static let horizontalPadding: CGFloat = 76.0
    public static let bottomPadding: CGFloat = 22.0

    public let notchRect: CGRect
    public let overlayFrame: CGRect
    public let localNotchRect: CGRect

    public init(notchRect: CGRect, overlayFrame: CGRect, localNotchRect: CGRect) {
        self.notchRect = notchRect
        self.overlayFrame = overlayFrame
        self.localNotchRect = localNotchRect
    }

    public static func compute(from info: NotchScreenInfo) -> NotchGeometry? {
        guard info.safeAreaTop > 0,
              let topLeft = info.auxiliaryTopLeft,
              let topRight = info.auxiliaryTopRight,
              topRight.minX > topLeft.maxX else {
            return nil
        }

        let notchMinX = topLeft.maxX
        let notchWidth = topRight.minX - topLeft.maxX
        let notchHeight = info.safeAreaTop
        let notchOriginY = info.screenFrame.maxY - notchHeight

        let notchRect = CGRect(
            x: notchMinX,
            y: notchOriginY,
            width: notchWidth,
            height: notchHeight
        )

        let overlayMinX = max(info.screenFrame.minX, notchRect.minX - horizontalPadding)
        let overlayMaxX = min(info.screenFrame.maxX, notchRect.maxX + horizontalPadding)
        let overlayMinY = max(info.screenFrame.minY, notchRect.minY - bottomPadding)
        let overlayMaxY = info.screenFrame.maxY

        let overlayFrame = CGRect(
            x: overlayMinX,
            y: overlayMinY,
            width: overlayMaxX - overlayMinX,
            height: overlayMaxY - overlayMinY
        )

        let localNotchRect = CGRect(
            x: notchRect.origin.x - overlayFrame.origin.x,
            y: notchRect.origin.y - overlayFrame.origin.y,
            width: notchRect.width,
            height: notchRect.height
        )

        return NotchGeometry(
            notchRect: notchRect,
            overlayFrame: overlayFrame,
            localNotchRect: localNotchRect
        )
    }
}

@MainActor
public enum NotchGeometryProvider {
    public static func activeNotchGeometry() -> NotchGeometry? {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return nil }

        if let main = NSScreen.main, let geometry = geometry(for: main) {
            return geometry
        }

        for screen in screens {
            if let geometry = geometry(for: screen) {
                return geometry
            }
        }

        return nil
    }

    public static func geometry(for screen: NSScreen) -> NotchGeometry? {
        let info = NotchScreenInfo(
            screenFrame: screen.frame,
            safeAreaTop: screen.safeAreaInsets.top,
            auxiliaryTopLeft: screen.auxiliaryTopLeftArea,
            auxiliaryTopRight: screen.auxiliaryTopRightArea
        )
        return NotchGeometry.compute(from: info)
    }
}
