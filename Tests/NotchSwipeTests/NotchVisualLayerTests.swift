import CoreGraphics
import Testing
@testable import NotchSwipeCore

@MainActor
struct NotchVisualLayerTests {
    private let sampleNotchRect = CGRect(x: 100, y: 0, width: 200, height: 32)

    @Test
    func contourPathIsDeterministicAndPhaseIndependent() {
        let pathA = NotchVisualLayer.traceUnifiedNotchContourPath(
            localNotchRect: sampleNotchRect,
            stretchX: 28,
            phase: 0,
            ampBoost: 5
        )
        let pathB = NotchVisualLayer.traceUnifiedNotchContourPath(
            localNotchRect: sampleNotchRect,
            stretchX: 28,
            phase: 1.5,
            ampBoost: 5
        )

        #expect(pathA.boundingBoxOfPath == pathB.boundingBoxOfPath)
        #expect(pathA == pathB)
    }

    @Test
    func filledWavePathIsDeterministicAndPhaseIndependent() {
        let waveA = NotchVisualLayer.traceFilledGraphicWavePath(
            localNotchRect: sampleNotchRect,
            stretchX: -28,
            phase: 0,
            spanScale: 1.0,
            ampBoost: 5
        )
        let waveB = NotchVisualLayer.traceFilledGraphicWavePath(
            localNotchRect: sampleNotchRect,
            stretchX: -28,
            phase: 1.5,
            spanScale: 1.0,
            ampBoost: 5
        )

        #expect(waveA.fillPath.boundingBoxOfPath == waveB.fillPath.boundingBoxOfPath)
        #expect(waveA.fillPath == waveB.fillPath)
        #expect(waveA.crestPath == waveB.crestPath)
    }

    @Test
    func leftAndRightStretchesProduceNonEmptyWaveFillPaths() {
        let leftWave = NotchVisualLayer.traceFilledGraphicWavePath(
            localNotchRect: sampleNotchRect,
            stretchX: -24,
            phase: 0,
            spanScale: 1.0,
            ampBoost: 4
        )
        let rightWave = NotchVisualLayer.traceFilledGraphicWavePath(
            localNotchRect: sampleNotchRect,
            stretchX: 24,
            phase: 0,
            spanScale: 1.0,
            ampBoost: 4
        )

        #expect(!leftWave.fillPath.isEmpty)
        #expect(!leftWave.fillPath.boundingBoxOfPath.isEmpty)
        #expect(!rightWave.fillPath.isEmpty)
        #expect(!rightWave.fillPath.boundingBoxOfPath.isEmpty)
    }

    @Test
    func contourPathIsSmoothNearZeroStretch() {
        let restPath = NotchVisualLayer.traceUnifiedNotchContourPath(
            localNotchRect: sampleNotchRect,
            stretchX: 0,
            phase: 0,
            ampBoost: 0
        )
        let slightPullPath = NotchVisualLayer.traceUnifiedNotchContourPath(
            localNotchRect: sampleNotchRect,
            stretchX: 0.5,
            phase: 0,
            ampBoost: 0.05
        )

        let restBox = restPath.boundingBoxOfPath
        let slightBox = slightPullPath.boundingBoxOfPath

        #expect(abs(slightBox.minX - restBox.minX) < 0.5)
        #expect(abs(slightBox.maxX - restBox.maxX) < 0.5)
        #expect(abs(slightBox.minY - restBox.minY) < 0.5)
        #expect(abs(slightBox.maxY - restBox.maxY) < 0.5)
    }

    @Test
    func waveFillIsStrictlyContainedWithinUnifiedContour() {
        for stretchX in [CGFloat(-28), CGFloat(28)] {
            let contour = NotchVisualLayer.traceUnifiedNotchContourPath(
                localNotchRect: sampleNotchRect,
                stretchX: stretchX,
                phase: 0,
                ampBoost: 4.0
            )
            let wave = NotchVisualLayer.traceFilledGraphicWavePath(
                localNotchRect: sampleNotchRect,
                stretchX: stretchX,
                phase: 0,
                spanScale: 1.0,
                ampBoost: 4.0
            )

            let contourBox = contour.boundingBoxOfPath
            let fillBox = wave.fillPath.boundingBoxOfPath
            let epsilon: CGFloat = 1e-4

            #expect(fillBox.minX >= contourBox.minX - epsilon)
            #expect(fillBox.maxX <= contourBox.maxX + epsilon)
            #expect(fillBox.minY >= contourBox.minY - epsilon)
            #expect(fillBox.maxY <= contourBox.maxY + epsilon)
        }
    }

    @Test
    func expandedNotchContourExpandsSymmetricallyForDoubleClickHalo() {
        let restPath = NotchVisualLayer.traceExpandedNotchContourPath(
            localNotchRect: sampleNotchRect,
            outset: 0
        )
        let expandedPath = NotchVisualLayer.traceExpandedNotchContourPath(
            localNotchRect: sampleNotchRect,
            outset: 10
        )

        let restBox = restPath.boundingBoxOfPath
        let expandedBox = expandedPath.boundingBoxOfPath

        #expect(expandedBox.minX < restBox.minX)
        #expect(expandedBox.maxX > restBox.maxX)
        #expect(expandedBox.maxY > restBox.maxY)
        #expect(abs(expandedBox.minY - restBox.minY) < 0.01)
    }

    @Test
    func reduceMotionDisablesGradientFlowAndSpringDisplayLink() {
        let layer = NotchVisualLayer()
        layer.reduceMotionProvider = { true }
        layer.configure(boundsSize: CGSize(width: 400, height: 60), localNotchRect: sampleNotchRect)

        layer.setHovering(true)
        #expect(!layer.isAnimatingGradientFlow)

        layer.updateDrag(stretchX: 28, progress: 0.8)
        layer.springBack(recoilVelocity: 0, pulse: true)
        #expect(!layer.isSpringActive)

        layer.triggerDoubleTapFeedback()
        #expect(!layer.isDoubleTapRippleActive)
    }

    @Test
    func auroraSurgeDisplacesSymmetricallyFromCenterToSidesWithinPadding() {
        let startFrame = NotchVisualLayer.traceAuroraSurgePaths(localNotchRect: sampleNotchRect, progress: 0.0)
        let earlyFrame = NotchVisualLayer.traceAuroraSurgePaths(localNotchRect: sampleNotchRect, progress: 0.25)
        let sideFrame = NotchVisualLayer.traceAuroraSurgePaths(localNotchRect: sampleNotchRect, progress: 0.65)
        let endFrame = NotchVisualLayer.traceAuroraSurgePaths(localNotchRect: sampleNotchRect, progress: 1.0)

        let restBox = startFrame.contourPath.boundingBoxOfPath
        let earlyBox = earlyFrame.contourPath.boundingBoxOfPath
        let sideBox = sideFrame.contourPath.boundingBoxOfPath
        let endBox = endFrame.contourPath.boundingBoxOfPath

        // Smooth zero displacement at start and end
        #expect(abs(startFrame.envelope) < 1e-4)
        #expect(abs(endFrame.envelope) < 1e-4)
        #expect(startFrame.crestPath.isEmpty)
        #expect(endFrame.crestPath.isEmpty)
        #expect(abs(endBox.maxY - restBox.maxY) < 0.01)

        // Early wave bulges outward at bottom center with active crest & fill
        #expect(earlyBox.maxY > restBox.maxY + 2.0)
        #expect(!earlyFrame.crestPath.isEmpty)
        #expect(!earlyFrame.fillPath.isEmpty)

        // Mid-late wave crest travels symmetrically outward from center toward both shoulders
        let earlyCrestBox = earlyFrame.crestPath.boundingBoxOfPath
        let sideCrestBox = sideFrame.crestPath.boundingBoxOfPath
        #expect(!sideFrame.crestPath.isEmpty)
        #expect(sideCrestBox.minX < earlyCrestBox.minX - 10.0)
        #expect(sideCrestBox.maxX > earlyCrestBox.maxX + 10.0)
        #expect(abs(sideCrestBox.midX - sampleNotchRect.midX) < 0.05)

        // Never exceeds overlay padding bounds
        #expect(earlyBox.maxY - restBox.maxY < NotchGeometry.bottomPadding * 0.5)
        #expect(abs(sideBox.minX - restBox.minX) < NotchGeometry.horizontalPadding * 0.25)
        #expect(abs(sideBox.maxX - restBox.maxX) < NotchGeometry.horizontalPadding * 0.25)
    }

    @Test
    func auroraSurgeRippleIsInterruptibleByDragAndReset() {
        let layer = NotchVisualLayer()
        layer.reduceMotionProvider = { false }
        layer.configure(boundsSize: CGSize(width: 400, height: 60), localNotchRect: sampleNotchRect)

        layer.triggerDoubleTapFeedback()
        layer.updateDrag(stretchX: 20, progress: 0.6)
        #expect(!layer.isDoubleTapRippleActive)

        layer.triggerDoubleTapFeedback()
        layer.stopAllAnimationsAndReset()
        #expect(!layer.isDoubleTapRippleActive)
        #expect(!layer.isSpringActive)
    }

    @Test
    func auroraSlipstreamPullExtendsAerodynamicallyWithVelocityBloomWithinPadding() {
        let restFrame = NotchVisualLayer.traceAuroraSlipstreamPaths(
            localNotchRect: sampleNotchRect,
            stretchX: 0,
            progress: 0
        )
        let rightFrame = NotchVisualLayer.traceAuroraSlipstreamPaths(
            localNotchRect: sampleNotchRect,
            stretchX: 32,
            progress: 1.0,
            velocity: 60
        )
        let fastRightFrame = NotchVisualLayer.traceAuroraSlipstreamPaths(
            localNotchRect: sampleNotchRect,
            stretchX: 32,
            progress: 1.0,
            velocity: 380
        )
        let leftFrame = NotchVisualLayer.traceAuroraSlipstreamPaths(
            localNotchRect: sampleNotchRect,
            stretchX: -32,
            progress: 1.0,
            velocity: -60
        )

        #expect(restFrame.fillAlpha == 0)
        #expect(restFrame.glowAlpha == 0)
        #expect(restFrame.crestPath.isEmpty)

        let restBox = restFrame.contourPath.boundingBoxOfPath
        let rightBox = rightFrame.contourPath.boundingBoxOfPath
        let leftBox = leftFrame.contourPath.boundingBoxOfPath

        // Pulled side extends outward smoothly while staying inside overlay padding
        #expect(rightBox.maxX > restBox.maxX + 20.0)
        #expect(rightBox.maxX - restBox.maxX < NotchGeometry.horizontalPadding)
        #expect(leftBox.minX < restBox.minX - 20.0)
        #expect(restBox.minX - leftBox.minX < NotchGeometry.horizontalPadding)
        #expect(abs((rightBox.maxX - restBox.maxX) - (restBox.minX - leftBox.minX)) < 0.05)

        // Luminous crest, fill, and velocity-reactive bloom
        #expect(!rightFrame.fillPath.isEmpty)
        #expect(!rightFrame.crestPath.isEmpty)
        #expect(!leftFrame.crestPath.isEmpty)
        #expect(rightFrame.glowAlpha > 0.5)
        #expect(rightFrame.crestAlpha > 0.5)
        #expect(fastRightFrame.glowRadius > rightFrame.glowRadius)
        #expect(fastRightFrame.innerSheenAlpha > rightFrame.innerSheenAlpha)
    }

    @Test
    func auroraSlipstreamRecoilSweepsAcrossBottomAndIsInterruptible() {
        let earlyRecoil = NotchVisualLayer.traceAuroraSlipstreamPaths(
            localNotchRect: sampleNotchRect,
            stretchX: 0,
            progress: 0,
            velocity: 0,
            recoilProgress: 0.25,
            recoilDir: 1
        )
        let lateRecoil = NotchVisualLayer.traceAuroraSlipstreamPaths(
            localNotchRect: sampleNotchRect,
            stretchX: 0,
            progress: 0,
            velocity: 0,
            recoilProgress: 0.75,
            recoilDir: 1
        )
        let endRecoil = NotchVisualLayer.traceAuroraSlipstreamPaths(
            localNotchRect: sampleNotchRect,
            stretchX: 0,
            progress: 0,
            velocity: 0,
            recoilProgress: 1.0,
            recoilDir: 1
        )

        #expect(!earlyRecoil.crestPath.isEmpty)
        #expect(!lateRecoil.crestPath.isEmpty)
        #expect(lateRecoil.crestPath.boundingBoxOfPath.midX < earlyRecoil.crestPath.boundingBoxOfPath.midX - 20.0)
        #expect(earlyRecoil.contourPath.boundingBoxOfPath.maxY - sampleNotchRect.maxY < NotchGeometry.bottomPadding * 0.5)
        #expect(endRecoil.crestPath.isEmpty)
        #expect(endRecoil.glowAlpha == 0)

        let layer = NotchVisualLayer()
        layer.reduceMotionProvider = { false }
        layer.configure(boundsSize: CGSize(width: 400, height: 60), localNotchRect: sampleNotchRect)

        layer.updateDrag(stretchX: 30, progress: 1.0)
        layer.springBack(recoilVelocity: 0, pulse: true)
        #expect(layer.isSlipstreamRecoilActive)

        // Interruptible by new drag
        layer.updateDrag(stretchX: -18, progress: 0.5)
        #expect(!layer.isSlipstreamRecoilActive)

        // Cancel release does not trigger commit recoil wave
        layer.springBack(recoilVelocity: 0, pulse: false)
        #expect(!layer.isSlipstreamRecoilActive)

        layer.stopAllAnimationsAndReset()
        #expect(!layer.isSpringActive)
        #expect(!layer.isSlipstreamRecoilActive)
    }

    @Test
    func auroraSlipstreamCrestHighlightIsUnbrokenSingleSubpathDuringPull() {
        func subpathCount(of path: CGPath) -> Int {
            var count = 0
            path.applyWithBlock { elementPointer in
                if elementPointer.pointee.type == .moveToPoint {
                    count += 1
                }
            }
            return count
        }

        let stretches: [CGFloat] = [-38, -32, -24, -18, -14, 14, 18, 24, 32, 38]
        let velocities: [CGFloat] = [0, 120, 360]

        for stretchX in stretches {
            let progress = min(1.0, abs(stretchX) / 32.0)
            for velocity in velocities {
                let frame = NotchVisualLayer.traceAuroraSlipstreamPaths(
                    localNotchRect: sampleNotchRect,
                    stretchX: stretchX,
                    progress: progress,
                    velocity: stretchX >= 0 ? velocity : -velocity
                )
                #expect(!frame.crestPath.isEmpty)
                #expect(subpathCount(of: frame.crestPath) == 1)

                let contourBox = frame.contourPath.boundingBoxOfPath
                let crestBox = frame.crestPath.boundingBoxOfPath
                #expect(abs(crestBox.minX - contourBox.minX) < 0.05)
                #expect(abs(crestBox.maxX - contourBox.maxX) < 0.05)
                #expect(abs(crestBox.minY - contourBox.minY) < 0.05)
                #expect(abs(crestBox.maxY - contourBox.maxY) < 0.05)
                #expect(contourBox.maxY > sampleNotchRect.maxY + 0.5)
                #expect(contourBox.maxY - sampleNotchRect.maxY < NotchGeometry.bottomPadding * 0.5)
            }
        }
    }

    @Test
    func spaceTransitionKeepsGradientFlowActiveUntilTransitionEnds() {
        let layer = NotchVisualLayer()
        layer.reduceMotionProvider = { false }
        layer.configure(boundsSize: CGSize(width: 400, height: 60), localNotchRect: sampleNotchRect)

        layer.setSpaceTransitionActive(true)
        #expect(layer.isSpaceTransitionVisible)
        #expect(layer.isAnimatingGradientFlow)

        // Hover exit during an active space transition must not clear transition state
        layer.setHovering(true)
        layer.setHovering(false)
        #expect(layer.isSpaceTransitionVisible)
        #expect(layer.isAnimatingGradientFlow)

        layer.setSpaceTransitionActive(false)
        #expect(!layer.isSpaceTransitionVisible)

        layer.setSpaceTransitionActive(true)
        layer.stopAllAnimationsAndReset()
        #expect(!layer.isSpaceTransitionVisible)
        #expect(!layer.isAnimatingGradientFlow)
    }

    @Test
    func restContourCutsStraightVerticallyAtTopWithoutShoulderFlare() {
        let restPath = NotchVisualLayer.traceUnifiedNotchContourPath(
            localNotchRect: sampleNotchRect,
            stretchX: 0,
            phase: 0,
            ampBoost: 0
        )
        let box = restPath.boundingBoxOfPath
        let epsilon: CGFloat = 1e-4

        // Left and right edges must cut straight at minX / maxX with zero outward flare
        #expect(abs(box.minX - sampleNotchRect.minX) < epsilon)
        #expect(abs(box.maxX - sampleNotchRect.maxX) < epsilon)
        #expect(abs(box.minY - sampleNotchRect.minY) < epsilon)
        #expect(abs(box.maxY - sampleNotchRect.maxY) < epsilon)

        let samples = NotchVisualLayer.sampleBaseContour(localNotchRect: sampleNotchRect, samplesPerHalf: 32)
        #expect(!samples.isEmpty)
        if let first = samples.first, let last = samples.last {
            #expect(abs(first.x - sampleNotchRect.minX) < epsilon)
            #expect(abs(first.y - sampleNotchRect.minY) < epsilon)
            #expect(abs(last.x - sampleNotchRect.maxX) < epsilon)
            #expect(abs(last.y - sampleNotchRect.minY) < epsilon)
        }
    }

    @Test
    func slipstreamRestAndEmptyFramesMatchMercuryChromeDefaults() {
        let emptyFrame = NotchVisualLayer.traceAuroraSlipstreamPaths(
            localNotchRect: .zero,
            stretchX: 0,
            progress: 0
        )
        #expect(emptyFrame.glowRadius == 4.2)
        #expect(emptyFrame.crestLineWidth == 2.0)

        let restFrame = NotchVisualLayer.traceAuroraSlipstreamPaths(
            localNotchRect: sampleNotchRect,
            stretchX: 0,
            progress: 0
        )
        #expect(restFrame.glowRadius == 4.2)
        #expect(restFrame.crestLineWidth == 2.0)
        #expect(restFrame.fillAlpha == 0)
        #expect(restFrame.crestAlpha == 0)
    }
}
