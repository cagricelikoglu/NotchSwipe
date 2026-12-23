import CoreGraphics
import Testing
@testable import NotchSwipeCore

@Suite("NotchGeometry Tests")
struct NotchGeometryTests {
    @Test("Notchless display returns nil when safeAreaTop is zero")
    func notchlessDisplayReturnsNilWhenSafeAreaTopIsZero() {
        let info = NotchScreenInfo(
            screenFrame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            safeAreaTop: 0,
            auxiliaryTopLeft: nil,
            auxiliaryTopRight: nil
        )
        #expect(NotchGeometry.compute(from: info) == nil)
    }

    @Test("Returns nil when auxiliary areas are missing")
    func returnsNilWhenAuxiliaryAreasMissing() {
        let infoLeftMissing = NotchScreenInfo(
            screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            safeAreaTop: 38,
            auxiliaryTopLeft: nil,
            auxiliaryTopRight: CGRect(x: 860, y: 944, width: 652, height: 38)
        )
        #expect(NotchGeometry.compute(from: infoLeftMissing) == nil)

        let infoRightMissing = NotchScreenInfo(
            screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            safeAreaTop: 38,
            auxiliaryTopLeft: CGRect(x: 0, y: 944, width: 652, height: 38),
            auxiliaryTopRight: nil
        )
        #expect(NotchGeometry.compute(from: infoRightMissing) == nil)
    }

    @Test("Returns nil when auxiliary areas overlap or touch")
    func returnsNilWhenAuxiliaryAreasOverlapOrTouch() {
        let touching = NotchScreenInfo(
            screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            safeAreaTop: 38,
            auxiliaryTopLeft: CGRect(x: 0, y: 944, width: 756, height: 38),
            auxiliaryTopRight: CGRect(x: 756, y: 944, width: 756, height: 38)
        )
        #expect(NotchGeometry.compute(from: touching) == nil)
    }

    @Test("Computes exact notch and overlay geometry")
    func computesExactNotchAndOverlayGeometry() throws {
        let info = NotchScreenInfo(
            screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            safeAreaTop: 38,
            auxiliaryTopLeft: CGRect(x: 0, y: 944, width: 656, height: 38),
            auxiliaryTopRight: CGRect(x: 856, y: 944, width: 656, height: 38)
        )

        let geometry = try #require(NotchGeometry.compute(from: info))

        #expect(geometry.notchRect == CGRect(x: 656, y: 944, width: 200, height: 38))
        #expect(geometry.overlayFrame == CGRect(x: 580, y: 922, width: 352, height: 60))
        #expect(geometry.localNotchRect == CGRect(x: 76, y: 22, width: 200, height: 38))
    }

    @Test("Clamps overlay horizontally inside screen frame")
    func clampsOverlayHorizontallyInsideScreenFrame() throws {
        let info = NotchScreenInfo(
            screenFrame: CGRect(x: 100, y: 50, width: 220, height: 500),
            safeAreaTop: 32,
            auxiliaryTopLeft: CGRect(x: 100, y: 518, width: 10, height: 32),
            auxiliaryTopRight: CGRect(x: 310, y: 518, width: 10, height: 32)
        )

        let geometry = try #require(NotchGeometry.compute(from: info))

        #expect(geometry.notchRect == CGRect(x: 110, y: 518, width: 200, height: 32))
        #expect(geometry.overlayFrame.minX == 100)
        #expect(geometry.overlayFrame.maxX == 320)
        #expect(geometry.overlayFrame.minY == 496)
        #expect(geometry.overlayFrame.maxY == 550)
        #expect(geometry.localNotchRect == CGRect(x: 10, y: 22, width: 200, height: 32))
    }
}
