import AppKit
import CoreGraphics
import CoreVideo
import Foundation
import QuartzCore

@MainActor
public final class NotchVisualLayer: CALayer {
    private static let gradientFlowKey = "notchswipe.gradient.flow"
    private static let contourOutset: CGFloat = 1.4
    private static let contourLineWidth: CGFloat = 2.0
    private static let defaultGlowRadius: CGFloat = 4.2
    private static let gradientFlowDuration: CFTimeInterval = 4.2
    private static let auroraSurgeDuration: CFTimeInterval = 0.38
    private static let auroraSurgeMaxAmplitude: CGFloat = 4.4
    private static let auroraSlipstreamRecoilDuration: CFTimeInterval = 0.34

    public struct AuroraSurgeFrame {
        public let contourPath: CGPath
        public let fillPath: CGPath
        public let crestPath: CGPath
        public let envelope: CGFloat
    }

    public struct AuroraSlipstreamFrame {
        public let contourPath: CGPath
        public let fillPath: CGPath
        public let crestPath: CGPath
        public let fillAlpha: CGFloat
        public let innerSheenAlpha: CGFloat
        public let glowAlpha: CGFloat
        public let glowRadius: CGFloat
        public let crestAlpha: CGFloat
        public let crestLineWidth: CGFloat
    }

    internal struct ContourSample {
        let x: CGFloat
        let y: CGFloat
        let nx: CGFloat
        let ny: CGFloat
        let s: CGFloat
    }

    public var reduceMotionProvider: () -> Bool = {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private static let unifiedSpectrumColors: [CGColor] = {
        // Mercury Chrome / Liquid Titanium palette: #FFFFFF, #E2E8F0, #94A3B8, #CBD5E1, #F8FAFC
        let cycle: [CGColor] = [
            NSColor(srgbRed: 1.000, green: 1.000, blue: 1.000, alpha: 1.0).cgColor, // #FFFFFF
            NSColor(srgbRed: 0.886, green: 0.910, blue: 0.941, alpha: 1.0).cgColor, // #E2E8F0
            NSColor(srgbRed: 0.580, green: 0.639, blue: 0.722, alpha: 1.0).cgColor, // #94A3B8
            NSColor(srgbRed: 0.796, green: 0.835, blue: 0.882, alpha: 1.0).cgColor, // #CBD5E1
            NSColor(srgbRed: 0.973, green: 0.980, blue: 0.988, alpha: 1.0).cgColor  // #F8FAFC
        ]
        // Two identical seamless cycles across 2x width (0.0...0.5 and 0.5...1.0 are pixel-identical)
        return cycle + cycle + [cycle[0]]
    }()

    private static let unifiedSpectrumLocations: [NSNumber] = [
        0.0, 0.1, 0.2, 0.3, 0.4,
        0.5, 0.6, 0.7, 0.8, 0.9,
        1.0
    ]

    private final class WeakLayerBox: @unchecked Sendable {
        weak var layer: NotchVisualLayer?
        init(_ layer: NotchVisualLayer) {
            self.layer = layer
        }
    }

    // Soft outward Mercury Chrome glow halo strictly hugging the traveling wave crest
    private let auroraGlowContainerLayer = CALayer()
    private let auroraGlowGradientLayer = CAGradientLayer()
    private let auroraGlowMask = CAShapeLayer()

    // Light-mode contrast armor underneath everything
    private let contrastBackdropLayer = CAShapeLayer()

    // Liquid obsidian core fill (seamless extension of the physical black notch)
    private let waveObsidianFillLayer = CAShapeLayer()

    // Subtle inner metallic sheen strictly inside the liquid wave body
    private let primaryWaveContainerLayer = CALayer()
    private let primaryWaveGradientLayer = CAGradientLayer()
    private let primaryWaveMask = CAShapeLayer()

    // Unified Mercury Chrome contour (notch + outer wave perimeter)
    private let hoverContainerLayer = CALayer()
    private let hoverGradientLayer = CAGradientLayer()
    private let hoverStrokeMask = CAShapeLayer()

    // Crisp specular glint overlaid on the contour during double-tap and slipstream drag
    private let doubleTapSheenLayer = CAShapeLayer()

    private var localNotchRect: CGRect = .zero
    private var configuredFlowWidth: CGFloat = 0
    private var isHovering: Bool = false
    private var isPressed: Bool = false
    private var isDragging: Bool = false
    private var isSpaceTransitionActive: Bool = false
    private var didSetupLayers: Bool = false

    nonisolated(unsafe) private var displayLink: CVDisplayLink?
    private var displayLinkGeneration: UInt64 = 0
    private var lastFrameTimestamp: CFTimeInterval = 0
    private var isSpringRunning: Bool = false
    private var isDoubleTapRippleRunning: Bool = false
    private var doubleTapRippleStartTime: CFTimeInterval = 0
    private var cachedAuroraBaseSamples: [ContourSample] = []

    // Spring & Aurora Slipstream drag/recoil state
    private var stretch: CGFloat = 0
    private var stretchVelocity: CGFloat = 0
    private var dragVelocity: CGFloat = 0
    private var lastDragTimestamp: CFTimeInterval = 0
    private var lastDragDirection: CGFloat = 1
    private var springDampingRatio: CGFloat = 0.98
    private var springResponse: CGFloat = 0.21
    private var isSlipstreamRecoilRunning: Bool = false
    private var slipstreamRecoilStartTime: CFTimeInterval = 0
    private var slipstreamRecoilDir: CGFloat = 1
    private var activePulseOpacity: CGFloat = 0

    private var visualNotchRect: CGRect {
        guard !localNotchRect.isEmpty else { return .zero }
        let outset = Self.contourOutset
        return CGRect(
            x: localNotchRect.minX - outset,
            y: localNotchRect.minY,
            width: localNotchRect.width + outset * 2.0,
            height: localNotchRect.height + outset
        )
    }

    internal var isAnimatingGradientFlow: Bool {
        hoverGradientLayer.animation(forKey: Self.gradientFlowKey) != nil
    }

    internal var isSpringActive: Bool {
        isSpringRunning
    }

    internal var isDoubleTapRippleActive: Bool {
        isDoubleTapRippleRunning
    }

    internal var isSlipstreamRecoilActive: Bool {
        isSlipstreamRecoilRunning
    }

    internal var isSpaceTransitionVisible: Bool {
        isSpaceTransitionActive
    }

    private var isReduceMotionEnabled: Bool {
        reduceMotionProvider()
    }

    public override init() {
        super.init()
    }

    public override init(layer: Any) {
        super.init(layer: layer)
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    deinit {
        if let displayLink {
            CVDisplayLinkStop(displayLink)
        }
    }

    private func setupLayers() {
        guard !didSetupLayers else { return }
        didSetupLayers = true

        isGeometryFlipped = true
        masksToBounds = false

        // 0. Mercury Chrome soft outward metallic glow halo
        auroraGlowContainerLayer.isGeometryFlipped = true
        auroraGlowContainerLayer.masksToBounds = false
        auroraGlowContainerLayer.opacity = 0
        auroraGlowMask.fillColor = nil
        auroraGlowMask.strokeColor = NSColor.white.withAlphaComponent(0.9).cgColor
        auroraGlowMask.lineWidth = 5.4
        auroraGlowMask.lineCap = .round
        auroraGlowMask.lineJoin = .round
        auroraGlowMask.shadowColor = NSColor.white.cgColor
        auroraGlowMask.shadowRadius = Self.defaultGlowRadius
        auroraGlowMask.shadowOpacity = 1.0
        auroraGlowMask.shadowOffset = .zero
        auroraGlowContainerLayer.mask = auroraGlowMask
        configureUnifiedGradient(auroraGlowGradientLayer)
        auroraGlowContainerLayer.addSublayer(auroraGlowGradientLayer)

        // 1. Light-mode contrast armor backdrop (underneath everything)
        contrastBackdropLayer.isGeometryFlipped = true
        contrastBackdropLayer.fillColor = nil
        contrastBackdropLayer.strokeColor = NSColor.black.withAlphaComponent(0.52).cgColor
        contrastBackdropLayer.lineWidth = 3.2
        contrastBackdropLayer.lineCap = .butt
        contrastBackdropLayer.lineJoin = .round
        contrastBackdropLayer.opacity = 0

        // 2. Liquid Obsidian Core Fill (seamless extension of the physical black notch)
        waveObsidianFillLayer.isGeometryFlipped = true
        waveObsidianFillLayer.fillColor = NSColor(srgbRed: 0.025, green: 0.025, blue: 0.04, alpha: 0.96).cgColor
        waveObsidianFillLayer.strokeColor = nil
        waveObsidianFillLayer.opacity = 0

        // 3. Subtle Inner Metallic Sheen (layered over obsidian core inside unified contour)
        primaryWaveContainerLayer.isGeometryFlipped = true
        primaryWaveContainerLayer.masksToBounds = false
        primaryWaveContainerLayer.opacity = 0
        primaryWaveMask.fillColor = NSColor.white.cgColor
        primaryWaveMask.strokeColor = nil
        primaryWaveContainerLayer.mask = primaryWaveMask
        configureUnifiedGradient(primaryWaveGradientLayer)
        primaryWaveContainerLayer.addSublayer(primaryWaveGradientLayer)

        // 4. Unified Contour (notch + outer wave perimeter, 100% outside physical notch, straight vertical cut at top)
        hoverContainerLayer.isGeometryFlipped = true
        hoverContainerLayer.masksToBounds = false
        hoverContainerLayer.opacity = 0
        hoverStrokeMask.fillColor = nil
        hoverStrokeMask.strokeColor = NSColor.white.cgColor
        hoverStrokeMask.lineWidth = Self.contourLineWidth
        hoverStrokeMask.lineCap = .butt
        hoverStrokeMask.lineJoin = .round
        hoverContainerLayer.mask = hoverStrokeMask
        configureUnifiedGradient(hoverGradientLayer)
        hoverContainerLayer.addSublayer(hoverGradientLayer)

        // 5. Crisp Specular Glint (double-tap Mission Control acknowledgement)
        doubleTapSheenLayer.isGeometryFlipped = true
        doubleTapSheenLayer.fillColor = nil
        doubleTapSheenLayer.strokeColor = NSColor.white.cgColor
        doubleTapSheenLayer.lineWidth = Self.contourLineWidth
        doubleTapSheenLayer.lineCap = .round
        doubleTapSheenLayer.lineJoin = .round
        doubleTapSheenLayer.opacity = 0

        addSublayer(auroraGlowContainerLayer)
        addSublayer(contrastBackdropLayer)
        addSublayer(waveObsidianFillLayer)
        addSublayer(primaryWaveContainerLayer)
        addSublayer(hoverContainerLayer)
        addSublayer(doubleTapSheenLayer)
    }

    private func configureUnifiedGradient(_ gradient: CAGradientLayer) {
        gradient.type = .axial
        gradient.startPoint = CGPoint(x: 0, y: 0.5)
        gradient.endPoint = CGPoint(x: 1, y: 0.5)
        gradient.colors = Self.unifiedSpectrumColors
        gradient.locations = Self.unifiedSpectrumLocations
    }

    public func configure(boundsSize: CGSize, localNotchRect: CGRect) {
        setupLayers()

        let previousWidth = bounds.width
        let flowWasActive = hoverGradientLayer.animation(forKey: Self.gradientFlowKey) != nil

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        let fullFrame = CGRect(origin: .zero, size: boundsSize)
        self.frame = fullFrame
        self.localNotchRect = localNotchRect

        auroraGlowContainerLayer.frame = fullFrame
        contrastBackdropLayer.frame = fullFrame
        waveObsidianFillLayer.frame = fullFrame
        hoverContainerLayer.frame = fullFrame
        primaryWaveContainerLayer.frame = fullFrame
        doubleTapSheenLayer.frame = fullFrame

        let gradientFrame = CGRect(x: 0, y: 0, width: boundsSize.width * 2, height: boundsSize.height)
        auroraGlowGradientLayer.frame = gradientFrame
        hoverGradientLayer.frame = gradientFrame
        primaryWaveGradientLayer.frame = gradientFrame

        let contourRect = visualNotchRect
        cachedAuroraBaseSamples = Self.sampleBaseContour(localNotchRect: contourRect, samplesPerHalf: 64)
        let initialPath = Self.traceUnifiedNotchContourPath(
            localNotchRect: contourRect,
            stretchX: stretch,
            phase: 0,
            ampBoost: 0
        )
        auroraGlowMask.path = nil
        contrastBackdropLayer.path = initialPath
        hoverStrokeMask.path = initialPath
        doubleTapSheenLayer.path = nil
        updateWaveLayers(stretchX: stretch, progress: 0)

        CATransaction.commit()

        if flowWasActive && abs(previousWidth - boundsSize.width) > 0.5 {
            restartGradientFlow()
        }
    }

    public func setHovering(_ hovering: Bool) {
        isHovering = hovering
        if hovering {
            ensureGradientFlow()
            animateHoverOpacity(to: 0.94, duration: 0.18, removeOnComplete: false)
        } else if !isPressed && !isDragging && !isSpringRunning && !isDoubleTapRippleRunning && !isSpaceTransitionActive {
            animateHoverOpacity(to: 0.0, duration: 0.22, removeOnComplete: true)
            animateWaveOpacity(primary: 0.0, duration: 0.18)
        }
    }

    public func setSpaceTransitionActive(_ active: Bool) {
        guard isSpaceTransitionActive != active else {
            if active && !isDragging {
                ensureGradientFlow()
            }
            return
        }
        isSpaceTransitionActive = active
        if active {
            ensureGradientFlow()
            if !isDragging {
                animateHoverOpacity(to: 0.94, duration: 0.08, removeOnComplete: false)
            }
        } else if !isHovering && !isPressed && !isDragging && !isSpringRunning && !isDoubleTapRippleRunning {
            animateHoverOpacity(to: 0.0, duration: 0.18, removeOnComplete: true)
            animateWaveOpacity(primary: 0.0, duration: 0.15)
        }
    }

    public func setPressed(_ pressed: Bool) {
        isPressed = pressed
        if pressed {
            ensureGradientFlow()
            animateHoverOpacity(to: 0.96, duration: 0.10, removeOnComplete: false)
        }
    }

    public func updateDrag(stretchX: CGFloat, progress: CGFloat) {
        let now = CACurrentMediaTime()
        if lastDragTimestamp > 0 {
            let dt = now - lastDragTimestamp
            if dt > 0.001 && dt < 0.15 {
                let instantVel = (stretchX - stretch) / CGFloat(dt)
                dragVelocity = dragVelocity * 0.35 + instantVel * 0.65
            } else if dt >= 0.15 {
                dragVelocity = 0
            }
        } else {
            dragVelocity = 0
        }
        lastDragTimestamp = now

        if abs(stretchX) > 0.1 {
            lastDragDirection = stretchX >= 0 ? 1 : -1
        }

        isDragging = true
        stopDisplayLink()
        isSpringRunning = false
        isDoubleTapRippleRunning = false
        isSlipstreamRecoilRunning = false

        stretch = stretchX
        stretchVelocity = 0

        ensureGradientFlow()

        let clampedProgress = min(1.0, max(0.0, progress))
        let contourOpacity = Float(0.88 + 0.10 * clampedProgress)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        contrastBackdropLayer.opacity = contourOpacity
        hoverContainerLayer.opacity = contourOpacity
        applySlipstreamFrame(
            stretchX: stretch,
            progress: clampedProgress,
            velocity: dragVelocity,
            recoilProgress: nil,
            recoilDir: lastDragDirection
        )
        CATransaction.commit()
    }

    public func springBack(recoilVelocity: CGFloat = 0, pulse: Bool = false) {
        isDragging = false
        lastDragTimestamp = 0
        if isReduceMotionEnabled {
            finishSpringAnimation()
            return
        }

        let dir: CGFloat = abs(stretch) > 0.1 ? (stretch >= 0 ? 1 : -1) : lastDragDirection
        if pulse {
            springDampingRatio = 0.84
            springResponse = 0.22
            let handoff = min(240.0, max(-240.0, dragVelocity * 0.25))
            stretchVelocity += recoilVelocity + handoff - dir * 95.0
            isSlipstreamRecoilRunning = true
            slipstreamRecoilStartTime = CACurrentMediaTime()
            slipstreamRecoilDir = dir
            activePulseOpacity = 1.0
        } else {
            springDampingRatio = 0.98
            springResponse = 0.21
            let handoff = min(200.0, max(-200.0, dragVelocity * 0.22))
            stretchVelocity += recoilVelocity + handoff
            isSlipstreamRecoilRunning = false
        }
        dragVelocity = 0
        startSpringDisplayLink()
    }

    public func triggerTapBounce() {
        isDragging = false
        ensureGradientFlow()
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        animateHoverOpacity(to: 0.98, duration: 0.08, removeOnComplete: false)

        guard !isReduceMotionEnabled else { return }

        let strokePulse = CAKeyframeAnimation(keyPath: "lineWidth")
        strokePulse.values = [Self.contourLineWidth, Self.contourLineWidth + 0.6, Self.contourLineWidth]
        strokePulse.keyTimes = [0.0, 0.35, 1.0]
        strokePulse.duration = 0.18
        strokePulse.timingFunction = CAMediaTimingFunction(name: .easeOut)
        hoverStrokeMask.removeAnimation(forKey: "notchswipe.tap.stroke")
        hoverStrokeMask.add(strokePulse, forKey: "notchswipe.tap.stroke")
    }

    public func triggerDoubleTapFeedback() {
        isDragging = false
        ensureGradientFlow()
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        animateHoverOpacity(to: 1.0, duration: 0.08, removeOnComplete: false)

        guard !isReduceMotionEnabled else { return }

        let contourRect = visualNotchRect
        guard !contourRect.isEmpty else { return }

        if cachedAuroraBaseSamples.isEmpty {
            cachedAuroraBaseSamples = Self.sampleBaseContour(localNotchRect: contourRect, samplesPerHalf: 64)
        }

        // Start Model 1B (Aurora Surge): smooth center-outward traveling liquid wave + luminous halo
        isSpringRunning = false
        isSlipstreamRecoilRunning = false
        stretch = 0
        stretchVelocity = 0
        dragVelocity = 0
        lastDragTimestamp = 0
        activePulseOpacity = 0
        isDoubleTapRippleRunning = true
        doubleTapRippleStartTime = CACurrentMediaTime()

        applyAuroraSurgeFrame(progress: 0.0)
        startAnimationDisplayLink()
    }

    public func stopAllAnimationsAndReset() {
        stopDisplayLink()
        isSpringRunning = false
        isDoubleTapRippleRunning = false
        isSlipstreamRecoilRunning = false
        isHovering = false
        isPressed = false
        isDragging = false
        isSpaceTransitionActive = false
        stretch = 0
        stretchVelocity = 0
        dragVelocity = 0
        lastDragTimestamp = 0
        activePulseOpacity = 0

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        removeGradientAnimations()
        auroraGlowContainerLayer.opacity = 0
        auroraGlowMask.path = nil
        auroraGlowMask.shadowRadius = Self.defaultGlowRadius
        contrastBackdropLayer.opacity = 0
        waveObsidianFillLayer.opacity = 0
        hoverContainerLayer.opacity = 0
        primaryWaveContainerLayer.opacity = 0
        doubleTapSheenLayer.opacity = 0
        doubleTapSheenLayer.lineWidth = Self.contourLineWidth
        let restPath = Self.traceUnifiedNotchContourPath(
            localNotchRect: visualNotchRect,
            stretchX: 0,
            phase: 0,
            ampBoost: 0
        )
        contrastBackdropLayer.path = restPath
        hoverStrokeMask.path = restPath
        doubleTapSheenLayer.path = nil
        waveObsidianFillLayer.path = nil
        primaryWaveMask.path = nil
        CATransaction.commit()
    }

    // MARK: - Unified Path Geometry

    private static func smoothstep(_ x: CGFloat) -> CGFloat {
        let clamped = min(1.0, max(0.0, x))
        return clamped * clamped * (3.0 - 2.0 * clamped)
    }

    private static func quadBezier(p0: CGPoint, p1: CGPoint, p2: CGPoint, u: CGFloat) -> CGPoint {
        let inv = 1.0 - u
        let x = inv * inv * p0.x + 2.0 * inv * u * p1.x + u * u * p2.x
        let y = inv * inv * p0.y + 2.0 * inv * u * p1.y + u * u * p2.y
        return CGPoint(x: x, y: y)
    }

    private static func restSidePoint(
        t: CGFloat,
        dir: CGFloat,
        edgeX: CGFloat,
        topY: CGFloat,
        bottomY: CGFloat,
        bottomR: CGFloat
    ) -> CGPoint {
        if t <= 0.42 {
            let u = t / 0.42
            return quadBezier(
                p0: CGPoint(x: edgeX - dir * bottomR, y: bottomY),
                p1: CGPoint(x: edgeX, y: bottomY),
                p2: CGPoint(x: edgeX, y: bottomY - bottomR),
                u: u
            )
        } else {
            let u = (t - 0.42) / 0.58
            let yStart = bottomY - bottomR
            return CGPoint(x: edgeX, y: yStart + (topY - yStart) * u)
        }
    }

    private static func blendedSidePoint(
        t: CGFloat,
        dir: CGFloat,
        edgeX: CGFloat,
        anchorX: CGFloat,
        topY: CGFloat,
        bottomY: CGFloat,
        height: CGFloat,
        bottomR: CGFloat,
        span: CGFloat,
        ampBoost: CGFloat,
        morph: CGFloat
    ) -> CGPoint {
        let rest = restSidePoint(
            t: t,
            dir: dir,
            edgeX: edgeX,
            topY: topY,
            bottomY: bottomY,
            bottomR: bottomR
        )
        let totalRun = bottomR + span
        let waveX = anchorX + dir * totalRun * t
        let waveY = wavePointY(t: t, topY: topY, height: height, ampBoost: ampBoost)
        return CGPoint(
            x: rest.x + (waveX - rest.x) * morph,
            y: rest.y + (waveY - rest.y) * morph
        )
    }

    private static func wavePointY(
        t: CGFloat,
        topY: CGFloat,
        height: CGFloat,
        ampBoost: CGFloat,
        power: CGFloat = 1.18
    ) -> CGFloat {
        let env = 0.5 * (1.0 + cos(CGFloat.pi * t))
        let shaped = pow(max(0, env), power)
        let s = sin(CGFloat.pi * t)
        let mid = s * s
        return max(topY, topY + (height + ampBoost * mid) * shaped)
    }

    public static func traceExpandedNotchContourPath(
        localNotchRect: CGRect,
        outset: CGFloat
    ) -> CGPath {
        let clampedOutset = max(0, outset)
        let expandedRect = CGRect(
            x: localNotchRect.minX - clampedOutset,
            y: localNotchRect.minY,
            width: localNotchRect.width + clampedOutset * 2.0,
            height: localNotchRect.height + clampedOutset
        )
        return traceUnifiedNotchContourPath(
            localNotchRect: expandedRect,
            stretchX: 0,
            phase: 0,
            ampBoost: 0
        )
    }

    internal static func sampleBaseContour(
        localNotchRect: CGRect,
        samplesPerHalf: Int = 64
    ) -> [ContourSample] {
        guard !localNotchRect.isEmpty, samplesPerHalf >= 4 else { return [] }

        let leftX = localNotchRect.minX
        let rightX = localNotchRect.maxX
        let topY = localNotchRect.minY
        let bottomY = localNotchRect.maxY
        let h = max(1, localNotchRect.height)
        let botR = min(11.0, h * 0.34)
        let midX = (leftX + rightX) * 0.5

        let segBottom = max(0, (rightX - botR) - midX)
        let segCorner = botR * 1.42
        let segWall = max(0, (bottomY - botR) - topY)
        let halfLen = max(1, segBottom + segCorner + segWall)

        func pointOnHalf(dist: CGFloat, dir: CGFloat) -> CGPoint {
            let edgeX = dir > 0 ? rightX : leftX
            if dist <= segBottom, segBottom > 0 {
                let u = dist / segBottom
                return CGPoint(x: midX + dir * segBottom * u, y: bottomY)
            }
            var d = dist - segBottom
            if d <= segCorner, segCorner > 0 {
                let u = d / segCorner
                return quadBezier(
                    p0: CGPoint(x: edgeX - dir * botR, y: bottomY),
                    p1: CGPoint(x: edgeX, y: bottomY),
                    p2: CGPoint(x: edgeX, y: bottomY - botR),
                    u: u
                )
            }
            d -= segCorner
            let u = segWall > 0 ? min(1, d / segWall) : 1
            return CGPoint(x: edgeX, y: (bottomY - botR) - segWall * u)
        }

        var rawPoints: [(pt: CGPoint, s: CGFloat)] = []
        rawPoints.reserveCapacity(samplesPerHalf * 2 + 1)

        for i in stride(from: samplesPerHalf, through: 1, by: -1) {
            let frac = CGFloat(i) / CGFloat(samplesPerHalf)
            rawPoints.append((pointOnHalf(dist: frac * halfLen, dir: -1), -frac))
        }
        rawPoints.append((CGPoint(x: midX, y: bottomY), 0))
        for i in 1...samplesPerHalf {
            let frac = CGFloat(i) / CGFloat(samplesPerHalf)
            rawPoints.append((pointOnHalf(dist: frac * halfLen, dir: 1), frac))
        }

        var samples: [ContourSample] = []
        samples.reserveCapacity(rawPoints.count)

        for i in 0..<rawPoints.count {
            let prev = rawPoints[max(0, i - 1)].pt
            let next = rawPoints[min(rawPoints.count - 1, i + 1)].pt
            let tx = next.x - prev.x
            let ty = next.y - prev.y
            let len = max(1e-5, hypot(tx, ty))
            // Left-to-right along bottom has tangent (+1, 0); outward (down) normal is (-ty, +tx)
            samples.append(
                ContourSample(
                    x: rawPoints[i].pt.x,
                    y: rawPoints[i].pt.y,
                    nx: -ty / len,
                    ny: tx / len,
                    s: rawPoints[i].s
                )
            )
        }

        return samples
    }

    public static func traceAuroraSurgePaths(
        localNotchRect: CGRect,
        progress: CGFloat
    ) -> AuroraSurgeFrame {
        let baseSamples = sampleBaseContour(localNotchRect: localNotchRect, samplesPerHalf: 64)
        return traceAuroraSurgePaths(
            baseSamples: baseSamples,
            topY: localNotchRect.minY,
            progress: progress
        )
    }

    internal static func traceAuroraSurgePaths(
        baseSamples: [ContourSample],
        topY: CGFloat,
        progress: CGFloat
    ) -> AuroraSurgeFrame {
        let contourPath = CGMutablePath()
        let fillPath = CGMutablePath()
        let crestPath = CGMutablePath()

        guard !baseSamples.isEmpty else {
            return AuroraSurgeFrame(contourPath: contourPath, fillPath: fillPath, crestPath: crestPath, envelope: 0)
        }

        let u = min(1.0, max(0.0, progress))
        let easedU = 1.0 - pow(1.0 - u, 1.25)
        let waveCenter = easedU * 1.20
        let env = sin(CGFloat.pi * u)
        let invTwoSigmaSq: CGFloat = 1.0 / (2.0 * 0.17 * 0.17)
        let crestThreshold: CGFloat = 0.22

        var isFirst = true
        var firstPoint = CGPoint.zero
        var lastPoint = CGPoint.zero
        var inCrestSegment = false

        for sample in baseSamples {
            let absS = abs(sample.s)
            let tipFade = 1.0 - smoothstep((absS - 0.86) / 0.14)
            let dist = absS - waveCenter
            let crest = exp(-(dist * dist) * invTwoSigmaSq)
            let disp = auroraSurgeMaxAmplitude * env * crest * tipFade

            let pt = CGPoint(
                x: sample.x + sample.nx * disp,
                y: max(topY, sample.y + sample.ny * disp)
            )

            if isFirst {
                contourPath.move(to: pt)
                fillPath.move(to: pt)
                firstPoint = pt
                isFirst = false
            } else {
                contourPath.addLine(to: pt)
                fillPath.addLine(to: pt)
            }
            lastPoint = pt

            let localCrest = crest * tipFade
            if env > 0.01 && localCrest >= crestThreshold {
                if !inCrestSegment {
                    crestPath.move(to: pt)
                    inCrestSegment = true
                } else {
                    crestPath.addLine(to: pt)
                }
            } else {
                inCrestSegment = false
            }
        }

        fillPath.addLine(to: CGPoint(x: lastPoint.x, y: topY))
        fillPath.addLine(to: CGPoint(x: firstPoint.x, y: topY))
        fillPath.closeSubpath()

        return AuroraSurgeFrame(
            contourPath: contourPath,
            fillPath: fillPath,
            crestPath: crestPath,
            envelope: env
        )
    }

    private func applyAuroraSurgeFrame(progress: CGFloat) {
        let contourRect = visualNotchRect
        guard !contourRect.isEmpty else { return }

        let frame = Self.traceAuroraSurgePaths(
            baseSamples: cachedAuroraBaseSamples,
            topY: contourRect.minY,
            progress: progress
        )

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        contrastBackdropLayer.path = frame.contourPath
        hoverStrokeMask.path = frame.contourPath

        waveObsidianFillLayer.path = frame.fillPath
        waveObsidianFillLayer.opacity = Float(0.96 * frame.envelope)

        primaryWaveMask.path = frame.fillPath
        primaryWaveContainerLayer.opacity = Float(0.34 * frame.envelope)

        auroraGlowMask.path = frame.crestPath
        auroraGlowMask.shadowRadius = Self.defaultGlowRadius
        auroraGlowContainerLayer.opacity = Float(0.42 * frame.envelope)

        doubleTapSheenLayer.path = frame.crestPath
        doubleTapSheenLayer.lineWidth = Self.contourLineWidth + 1.2 * frame.envelope
        doubleTapSheenLayer.opacity = Float(0.85 * frame.envelope)
        CATransaction.commit()
    }

    // MARK: - Model 2C: Aurora Slipstream (Volume-Conserving Elastic Pull + Velocity Bloom)

    public static func traceAuroraSlipstreamPaths(
        localNotchRect: CGRect,
        stretchX: CGFloat,
        progress: CGFloat,
        velocity: CGFloat = 0,
        recoilProgress: CGFloat? = nil,
        recoilDir: CGFloat = 1
    ) -> AuroraSlipstreamFrame {
        let contourPath = CGMutablePath()
        let fillPath = CGMutablePath()
        let crestPath = CGMutablePath()

        guard !localNotchRect.isEmpty else {
            return AuroraSlipstreamFrame(
                contourPath: contourPath,
                fillPath: fillPath,
                crestPath: crestPath,
                fillAlpha: 0,
                innerSheenAlpha: 0,
                glowAlpha: 0,
                glowRadius: Self.defaultGlowRadius,
                crestAlpha: 0,
                crestLineWidth: Self.contourLineWidth
            )
        }

        let leftX = localNotchRect.minX
        let rightX = localNotchRect.maxX
        let topY = localNotchRect.minY
        let bottomY = localNotchRect.maxY
        let h = max(1, localNotchRect.height)
        let botR = min(11.0, h * 0.34)

        let absStretch = abs(stretchX)
        let dir: CGFloat = stretchX >= 0 ? 1 : -1
        let pullNorm = min(1.35, max(0, absStretch / 32.0))
        let velBoost = min(0.55, max(0, abs(velocity) / 420.0))
        let readyBoost = smoothstep((progress - 0.85) / 0.15)

        let surgeU = recoilProgress.map { min(1.0, max(0.0, $0)) }
        let surgeEnv: CGFloat = surgeU.map { sin(CGFloat.pi * $0) } ?? 0
        let activeRecoilDir: CGFloat = recoilDir >= 0 ? 1 : -1
        let recoilPos: CGFloat = surgeU.map {
            activeRecoilDir * (0.95 - (1.0 - pow(1.0 - $0, 1.4)) * 1.85)
        } ?? 0

        if absStretch < 0.08 && surgeEnv < 0.01 {
            let restPath = traceUnifiedNotchContourPath(
                localNotchRect: localNotchRect,
                stretchX: 0,
                phase: 0,
                ampBoost: 0
            )
            return AuroraSlipstreamFrame(
                contourPath: restPath,
                fillPath: fillPath,
                crestPath: crestPath,
                fillAlpha: 0,
                innerSheenAlpha: 0,
                glowAlpha: 0,
                glowRadius: Self.defaultGlowRadius,
                crestAlpha: 0,
                crestLineWidth: Self.contourLineWidth
            )
        }

        let morph = smoothstep(min(1.0, absStretch / 12.0))
        let span = absStretch * 0.96
        let ampBoost = 2.0 * pullNorm + 3.0 * velBoost

        let sideSamples = 56
        let bottomSamples = 44
        let crestThreshold: CGFloat = 0.22
        let isDraggingPull = absStretch > 0.08
        let baseDragGlow = isDraggingPull
            ? (0.34 + 0.34 * min(1.0, pullNorm) + 0.16 * velBoost + 0.14 * readyBoost)
            : 0
        let junctionCrest = (0.45 + 0.25 * velBoost) * min(1.0, pullNorm)
        let bottomLiquidSag = isDraggingPull
            ? (1.8 * min(1.0, pullNorm) + 1.2 * velBoost)
            : 0

        var points: [(pt: CGPoint, crest: CGFloat)] = []
        points.reserveCapacity((sideSamples + 1) * 2 + bottomSamples)

        func appendSide(sideDir: CGFloat, reverse: Bool) {
            let edgeX = sideDir > 0 ? rightX : leftX
            let anchorX = sideDir > 0 ? (rightX - botR) : (leftX + botR)
            let isPulled = isDraggingPull && sideDir == dir
            let totalRun = botR + span

            for idx in 0...sideSamples {
                let t = reverse
                    ? (1.0 - CGFloat(idx) / CGFloat(sideSamples))
                    : (CGFloat(idx) / CGFloat(sideSamples))
                let rest = restSidePoint(
                    t: t,
                    dir: sideDir,
                    edgeX: edgeX,
                    topY: topY,
                    bottomY: bottomY,
                    bottomR: botR
                )

                var x = rest.x
                var y = rest.y
                var crest: CGFloat = baseDragGlow

                if isPulled {
                    let curvedT = pow(max(0, t), 0.90)
                    let waveX = anchorX + sideDir * totalRun * curvedT
                    let waveY = wavePointY(t: t, topY: topY, height: h, ampBoost: ampBoost, power: 1.28)
                    x = rest.x + (waveX - rest.x) * morph
                    y = rest.y + (waveY - rest.y) * morph

                    let crestCenter = 0.42 + 0.16 * min(1.0, pullNorm)
                    let d = t - crestCenter
                    let tipFade = 1.0 - smoothstep((t - 0.90) / 0.10)
                    let dragCrest = exp(-(d * d) / (2.0 * 0.27 * 0.27))
                        * tipFade
                        * (0.50 + 0.50 * min(1.0, pullNorm) + 0.35 * velBoost + 0.20 * readyBoost)
                    let junctionBridge = junctionCrest * (1.0 - smoothstep((t - 0.05) / 0.45))
                    crest = max(crest, max(dragCrest, junctionBridge))
                } else if isDraggingPull {
                    // Volume-conserving opposite-side liquid tuck and tension
                    let tuckEnv = sin(CGFloat.pi * t)
                    x += dir * (2.2 * min(1.0, pullNorm) + 0.8 * velBoost) * tuckEnv
                    y = max(topY, y + 0.8 * min(1.0, pullNorm) * tuckEnv)
                }

                if surgeEnv > 0.01 {
                    let sApprox = sideDir * (0.5 + 0.5 * t)
                    let dR = sApprox - recoilPos
                    let tipFade = 1.0 - smoothstep((t - 0.86) / 0.14)
                    let rCrest = exp(-(dR * dR) / (2.0 * 0.20 * 0.20)) * surgeEnv * tipFade
                    y = max(topY, y + 3.2 * rCrest * (1.0 - t * 0.5))
                    x += sideDir * 2.4 * rCrest
                    crest = max(crest, rCrest * 0.95)
                }

                points.append((CGPoint(x: x, y: y), min(1.0, max(0.0, crest))))
            }
        }

        // Left side (top shoulder -> bottom corner)
        appendSide(sideDir: -1, reverse: true)

        // Bottom edge (left corner -> right corner)
        let bStart = leftX + botR
        let bEnd = rightX - botR
        for i in 1..<bottomSamples {
            let u = CGFloat(i) / CGFloat(bottomSamples)
            let x = bStart + (bEnd - bStart) * u
            let sApprox = (u - 0.5) * 1.0
            let edgeBias = dir > 0 ? u : (1.0 - u)
            var y = bottomY
            if bottomLiquidSag > 0 {
                let sagEnv = sin(CGFloat.pi * u) * (0.65 + 0.35 * edgeBias)
                y += bottomLiquidSag * sagEnv
            }

            var crest = max(baseDragGlow, smoothstep((edgeBias - 0.55) / 0.45) * junctionCrest)

            if surgeEnv > 0.01 {
                let dR = sApprox - recoilPos
                let rCrest = exp(-(dR * dR) / (2.0 * 0.18 * 0.18)) * surgeEnv
                y += 3.6 * rCrest
                crest = max(crest, rCrest)
            }

            points.append((CGPoint(x: x, y: y), min(1.0, max(0.0, crest))))
        }

        // Right side (bottom corner -> top shoulder)
        appendSide(sideDir: 1, reverse: false)

        var isFirst = true
        var firstPoint = CGPoint.zero
        var lastPoint = CGPoint.zero
        var inCrestSegment = false
        var maxCrest: CGFloat = 0

        for sample in points {
            let pt = sample.pt
            if isFirst {
                contourPath.move(to: pt)
                fillPath.move(to: pt)
                firstPoint = pt
                isFirst = false
            } else {
                contourPath.addLine(to: pt)
                fillPath.addLine(to: pt)
            }
            lastPoint = pt

            if sample.crest > maxCrest {
                maxCrest = sample.crest
            }

            if sample.crest >= crestThreshold {
                if !inCrestSegment {
                    crestPath.move(to: pt)
                    inCrestSegment = true
                } else {
                    crestPath.addLine(to: pt)
                }
            } else {
                inCrestSegment = false
            }
        }

        fillPath.addLine(to: CGPoint(x: lastPoint.x, y: topY))
        fillPath.addLine(to: CGPoint(x: firstPoint.x, y: topY))
        fillPath.closeSubpath()

        let activeEnv = max(min(1.0, pullNorm * 1.15), surgeEnv)
        let fillAlpha = 0.96 * activeEnv
        let innerSheenAlpha = (0.36 + 0.16 * velBoost + 0.12 * readyBoost) * activeEnv
        let glowAlpha = min(1.0, (0.58 + 0.24 * velBoost + 0.14 * readyBoost) * activeEnv)
        let glowRadius = Self.defaultGlowRadius + 1.2 * min(1.0, pullNorm) + 2.0 * velBoost
        let crestAlpha = min(1.0, (0.76 + 0.18 * readyBoost) * maxCrest * activeEnv)
        let crestLineWidth = Self.contourLineWidth + (1.0 + 0.40 * velBoost) * maxCrest * activeEnv

        return AuroraSlipstreamFrame(
            contourPath: contourPath,
            fillPath: fillPath,
            crestPath: crestPath,
            fillAlpha: fillAlpha,
            innerSheenAlpha: innerSheenAlpha,
            glowAlpha: glowAlpha,
            glowRadius: glowRadius,
            crestAlpha: crestAlpha,
            crestLineWidth: crestLineWidth
        )
    }

    private func applySlipstreamFrame(
        stretchX: CGFloat,
        progress: CGFloat,
        velocity: CGFloat,
        recoilProgress: CGFloat?,
        recoilDir: CGFloat
    ) {
        let contourRect = visualNotchRect
        guard !contourRect.isEmpty else { return }

        let frame = Self.traceAuroraSlipstreamPaths(
            localNotchRect: contourRect,
            stretchX: stretchX,
            progress: progress,
            velocity: velocity,
            recoilProgress: recoilProgress,
            recoilDir: recoilDir
        )

        contrastBackdropLayer.path = frame.contourPath
        hoverStrokeMask.path = frame.contourPath

        if frame.fillAlpha > 0.005 {
            waveObsidianFillLayer.path = frame.fillPath
            waveObsidianFillLayer.opacity = Float(frame.fillAlpha)
            primaryWaveMask.path = frame.fillPath
            primaryWaveContainerLayer.opacity = Float(frame.innerSheenAlpha)
        } else {
            waveObsidianFillLayer.opacity = 0
            waveObsidianFillLayer.path = nil
            primaryWaveContainerLayer.opacity = 0
            primaryWaveMask.path = nil
        }

        if frame.glowAlpha > 0.005 && !frame.crestPath.isEmpty {
            auroraGlowMask.path = frame.crestPath
            auroraGlowMask.shadowRadius = frame.glowRadius
            auroraGlowContainerLayer.opacity = Float(frame.glowAlpha)
        } else {
            auroraGlowContainerLayer.opacity = 0
            auroraGlowMask.path = nil
        }

        if frame.crestAlpha > 0.005 && !frame.crestPath.isEmpty {
            doubleTapSheenLayer.path = frame.crestPath
            doubleTapSheenLayer.lineWidth = frame.crestLineWidth
            doubleTapSheenLayer.opacity = Float(frame.crestAlpha)
        } else {
            doubleTapSheenLayer.opacity = 0
            doubleTapSheenLayer.path = nil
            doubleTapSheenLayer.lineWidth = Self.contourLineWidth
        }
    }

    public static func traceUnifiedNotchContourPath(
        localNotchRect: CGRect,
        stretchX: CGFloat,
        phase: CGFloat = 0,
        ampBoost: CGFloat
    ) -> CGPath {
        _ = phase
        let path = CGMutablePath()
        let h = max(1, localNotchRect.height)
        let bottomR = min(11.0, h * 0.34)

        let leftX = localNotchRect.minX
        let rightX = localNotchRect.maxX
        let topY = localNotchRect.minY
        let bottomY = localNotchRect.maxY

        let absStretch = abs(stretchX)
        if absStretch <= 0.0001 {
            path.move(to: CGPoint(x: leftX, y: topY))
            path.addLine(to: CGPoint(x: leftX, y: bottomY - bottomR))
            path.addQuadCurve(to: CGPoint(x: leftX + bottomR, y: bottomY), control: CGPoint(x: leftX, y: bottomY))
            path.addLine(to: CGPoint(x: rightX - bottomR, y: bottomY))
            path.addQuadCurve(to: CGPoint(x: rightX, y: bottomY - bottomR), control: CGPoint(x: rightX, y: bottomY))
            path.addLine(to: CGPoint(x: rightX, y: topY))
            return path
        }

        let morph = smoothstep(min(1.0, absStretch / 14.0))
        let span = absStretch * 0.72
        let samples = 64

        if stretchX > 0 {
            // Straight left vertical cut -> left wall -> bottom edge -> smoothly morphed right wave to top bezel
            path.move(to: CGPoint(x: leftX, y: topY))
            path.addLine(to: CGPoint(x: leftX, y: bottomY - bottomR))
            path.addQuadCurve(to: CGPoint(x: leftX + bottomR, y: bottomY), control: CGPoint(x: leftX, y: bottomY))
            path.addLine(to: CGPoint(x: rightX - bottomR, y: bottomY))

            let anchorX = rightX - bottomR
            for i in 1...samples {
                let t = CGFloat(i) / CGFloat(samples)
                let pt = blendedSidePoint(
                    t: t,
                    dir: 1,
                    edgeX: rightX,
                    anchorX: anchorX,
                    topY: topY,
                    bottomY: bottomY,
                    height: h,
                    bottomR: bottomR,
                    span: span,
                    ampBoost: ampBoost,
                    morph: morph
                )
                path.addLine(to: pt)
            }
        } else {
            // Symmetric: smoothly morphed left wave -> bottom edge -> right wall -> straight right vertical cut
            let anchorX = leftX + bottomR
            let startPt = blendedSidePoint(
                t: 1.0,
                dir: -1,
                edgeX: leftX,
                anchorX: anchorX,
                topY: topY,
                bottomY: bottomY,
                height: h,
                bottomR: bottomR,
                span: span,
                ampBoost: ampBoost,
                morph: morph
            )
            path.move(to: startPt)

            for i in stride(from: samples - 1, through: 0, by: -1) {
                let t = CGFloat(i) / CGFloat(samples)
                let pt = blendedSidePoint(
                    t: t,
                    dir: -1,
                    edgeX: leftX,
                    anchorX: anchorX,
                    topY: topY,
                    bottomY: bottomY,
                    height: h,
                    bottomR: bottomR,
                    span: span,
                    ampBoost: ampBoost,
                    morph: morph
                )
                path.addLine(to: pt)
            }

            path.addLine(to: CGPoint(x: rightX - bottomR, y: bottomY))
            path.addQuadCurve(to: CGPoint(x: rightX, y: bottomY - bottomR), control: CGPoint(x: rightX, y: bottomY))
            path.addLine(to: CGPoint(x: rightX, y: topY))
        }

        return path
    }

    public static func traceFilledGraphicWavePath(
        localNotchRect: CGRect,
        stretchX: CGFloat,
        phase: CGFloat = 0,
        spanScale: CGFloat = 1.0,
        ampBoost: CGFloat
    ) -> (fillPath: CGPath, crestPath: CGPath) {
        _ = phase
        let fillPath = CGMutablePath()
        let crestPath = CGMutablePath()

        let absStretch = abs(stretchX)
        guard absStretch > 0.0001 else {
            return (fillPath, crestPath)
        }

        let h = max(1, localNotchRect.height)
        let bottomR = min(11.0, h * 0.34)
        let topY = localNotchRect.minY
        let bottomY = localNotchRect.maxY
        let morph = smoothstep(min(1.0, absStretch / 14.0))
        let span = absStretch * 0.72 * spanScale
        let samples = 64

        let dir: CGFloat = stretchX >= 0 ? 1 : -1
        let edgeX: CGFloat = dir > 0 ? localNotchRect.maxX : localNotchRect.minX
        let anchorX: CGFloat = dir > 0 ? (localNotchRect.maxX - bottomR) : (localNotchRect.minX + bottomR)

        let outerStart = blendedSidePoint(
            t: 1.0,
            dir: dir,
            edgeX: edgeX,
            anchorX: anchorX,
            topY: topY,
            bottomY: bottomY,
            height: h,
            bottomR: bottomR,
            span: span,
            ampBoost: ampBoost,
            morph: morph
        )

        fillPath.move(to: CGPoint(x: anchorX, y: topY))
        fillPath.addLine(to: outerStart)

        var crestPoints: [CGPoint] = []
        crestPoints.reserveCapacity(samples + 1)

        for i in stride(from: samples, through: 0, by: -1) {
            let t = CGFloat(i) / CGFloat(samples)
            let point = blendedSidePoint(
                t: t,
                dir: dir,
                edgeX: edgeX,
                anchorX: anchorX,
                topY: topY,
                bottomY: bottomY,
                height: h,
                bottomR: bottomR,
                span: span,
                ampBoost: ampBoost,
                morph: morph
            )
            fillPath.addLine(to: point)
            crestPoints.append(point)
        }
        fillPath.closeSubpath()

        if let first = crestPoints.first {
            crestPath.move(to: first)
            for point in crestPoints.dropFirst() {
                crestPath.addLine(to: point)
            }
        }

        return (fillPath, crestPath)
    }

    private func updateWaveLayers(stretchX: CGFloat, progress: CGFloat) {
        let contourRect = visualNotchRect
        let absStretch = abs(stretchX)
        let p = max(min(1.0, progress), min(1.0, absStretch / 34.0))
        let boost = p * 4.5

        let unifiedPath = Self.traceUnifiedNotchContourPath(
            localNotchRect: contourRect,
            stretchX: stretchX,
            phase: 0,
            ampBoost: boost
        )
        contrastBackdropLayer.path = unifiedPath
        hoverStrokeMask.path = unifiedPath

        guard absStretch > 0.0001 else {
            waveObsidianFillLayer.opacity = 0
            waveObsidianFillLayer.path = nil
            primaryWaveContainerLayer.opacity = 0
            primaryWaveMask.path = nil
            return
        }

        let primary = Self.traceFilledGraphicWavePath(
            localNotchRect: contourRect,
            stretchX: stretchX,
            phase: 0,
            spanScale: 1.0,
            ampBoost: boost
        )

        waveObsidianFillLayer.path = primary.fillPath
        waveObsidianFillLayer.opacity = Float(min(1.0, p * 1.15))

        primaryWaveMask.path = primary.fillPath
        primaryWaveContainerLayer.opacity = Float(0.22 * p)
    }

    // MARK: - Synchronized GPU Gradient Flow

    private func ensureGradientFlow() {
        guard !isReduceMotionEnabled else {
            configuredFlowWidth = 0
            auroraGlowGradientLayer.removeAnimation(forKey: Self.gradientFlowKey)
            hoverGradientLayer.removeAnimation(forKey: Self.gradientFlowKey)
            primaryWaveGradientLayer.removeAnimation(forKey: Self.gradientFlowKey)
            return
        }

        let width = bounds.width
        guard width > 0 else { return }

        if hoverGradientLayer.animation(forKey: Self.gradientFlowKey) != nil,
           abs(configuredFlowWidth - width) <= 0.5 {
            return
        }

        restartGradientFlow()
    }

    private func restartGradientFlow() {
        guard !isReduceMotionEnabled else { return }
        let width = bounds.width
        guard width > 0 else { return }
        configuredFlowWidth = width

        let startTime = CACurrentMediaTime()
        let flow = CABasicAnimation(keyPath: "transform.translation.x")
        flow.fromValue = 0.0
        flow.toValue = -width
        flow.duration = Self.gradientFlowDuration
        flow.repeatCount = .infinity
        flow.timingFunction = CAMediaTimingFunction(name: .linear)
        flow.isRemovedOnCompletion = false
        flow.beginTime = startTime

        for gradient in [auroraGlowGradientLayer, hoverGradientLayer, primaryWaveGradientLayer] {
            gradient.removeAnimation(forKey: Self.gradientFlowKey)
            gradient.add(flow, forKey: Self.gradientFlowKey)
        }
    }

    private func removeGradientAnimations() {
        configuredFlowWidth = 0
        auroraGlowGradientLayer.removeAllAnimations()
        auroraGlowContainerLayer.removeAllAnimations()
        hoverGradientLayer.removeAllAnimations()
        primaryWaveGradientLayer.removeAllAnimations()
        hoverContainerLayer.removeAllAnimations()
        contrastBackdropLayer.removeAllAnimations()
        waveObsidianFillLayer.removeAllAnimations()
        hoverStrokeMask.removeAllAnimations()
        doubleTapSheenLayer.removeAllAnimations()
    }

    private func animateHoverOpacity(to value: Float, duration: CFTimeInterval, removeOnComplete: Bool) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(duration)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeInEaseOut))
        CATransaction.setCompletionBlock { [weak self] in
            guard let self,
                  removeOnComplete,
                  !self.isHovering,
                  !self.isPressed,
                  !self.isDragging,
                  !self.isSpringRunning,
                  !self.isDoubleTapRippleRunning,
                  !self.isSpaceTransitionActive else {
                return
            }
            self.removeGradientAnimations()
        }
        contrastBackdropLayer.opacity = value
        hoverContainerLayer.opacity = value
        CATransaction.commit()
    }

    private func animateWaveOpacity(primary: Float, duration: CFTimeInterval) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(duration)
        waveObsidianFillLayer.opacity = primary
        primaryWaveContainerLayer.opacity = primary
        CATransaction.commit()
    }

    // MARK: - Short-lived CVDisplayLink (Spring Recoil & Aurora Surge Ripple)

    private func startSpringDisplayLink() {
        guard !isSpringRunning else { return }
        isDoubleTapRippleRunning = false
        isSpringRunning = true
        lastFrameTimestamp = CACurrentMediaTime()
        startAnimationDisplayLink()
    }

    private func startAnimationDisplayLink() {
        guard displayLink == nil else { return }

        var link: CVDisplayLink?
        let status = CVDisplayLinkCreateWithActiveCGDisplays(&link)
        guard status == kCVReturnSuccess, let displayLink = link else {
            if isDoubleTapRippleRunning {
                finishDoubleTapRipple()
            }
            if isSpringRunning {
                finishSpringAnimation()
            }
            return
        }

        displayLinkGeneration &+= 1
        let generation = displayLinkGeneration
        let box = WeakLayerBox(self)
        let outputStatus = CVDisplayLinkSetOutputHandler(displayLink) { _, _, _, _, _ in
            Task { @MainActor in
                box.layer?.stepAnimationFrame(generation: generation)
            }
            return kCVReturnSuccess
        }

        guard outputStatus == kCVReturnSuccess else {
            if isDoubleTapRippleRunning {
                finishDoubleTapRipple()
            }
            if isSpringRunning {
                finishSpringAnimation()
            }
            return
        }

        self.displayLink = displayLink
        CVDisplayLinkStart(displayLink)
    }

    private func stopDisplayLink() {
        displayLinkGeneration &+= 1
        if let displayLink {
            CVDisplayLinkStop(displayLink)
            self.displayLink = nil
        }
    }

    private func stepAnimationFrame(generation: UInt64) {
        guard generation == displayLinkGeneration else { return }
        if isDoubleTapRippleRunning {
            stepAuroraSurgeRipple()
        } else if isSpringRunning {
            stepSpringPhysics()
        } else {
            stopDisplayLink()
        }
    }

    private func stepAuroraSurgeRipple() {
        let elapsed = CACurrentMediaTime() - doubleTapRippleStartTime
        let progress = CGFloat(elapsed / Self.auroraSurgeDuration)
        if progress >= 1.0 {
            finishDoubleTapRipple()
            return
        }
        applyAuroraSurgeFrame(progress: progress)
    }

    private func finishDoubleTapRipple() {
        isDoubleTapRippleRunning = false
        if !isSpringRunning {
            stopDisplayLink()
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        auroraGlowContainerLayer.opacity = 0
        auroraGlowMask.path = nil
        auroraGlowMask.shadowRadius = Self.defaultGlowRadius
        doubleTapSheenLayer.opacity = 0
        doubleTapSheenLayer.path = nil
        doubleTapSheenLayer.lineWidth = Self.contourLineWidth
        updateWaveLayers(stretchX: 0, progress: 0)
        CATransaction.commit()

        if !isHovering && !isDragging && !isSpaceTransitionActive {
            animateHoverOpacity(to: 0.0, duration: 0.22, removeOnComplete: true)
        } else if isHovering || isSpaceTransitionActive {
            animateHoverOpacity(to: 0.94, duration: 0.18, removeOnComplete: false)
        }
    }

    private func stepSpringPhysics() {
        guard isSpringRunning else {
            stopDisplayLink()
            return
        }

        let now = CACurrentMediaTime()
        let rawDt = now - lastFrameTimestamp
        lastFrameTimestamp = now
        let dt = CGFloat(min(max(rawDt, 1.0 / 240.0), 1.0 / 30.0))

        let dampingRatio = springDampingRatio
        let response = springResponse
        let omega: CGFloat = (2.0 * CGFloat.pi) / response
        let k: CGFloat = omega * omega
        let c: CGFloat = 2.0 * dampingRatio * omega

        let previousStretch = stretch
        let accel = (-k * stretch) - (c * stretchVelocity)
        stretchVelocity += accel * dt
        stretch += stretchVelocity * dt

        // Prevent overshoot past 0 so the pulled side never flips to the opposite shoulder;
        // on commit, the slipstream recoil wave carries momentum smoothly across the bottom edge.
        if (previousStretch > 0 && stretch < 0) || (previousStretch < 0 && stretch > 0) {
            stretch = 0
            stretchVelocity = 0
        }

        if activePulseOpacity > 0 {
            activePulseOpacity = max(0, activePulseOpacity - dt * 2.8)
        }

        var recoilProgress: CGFloat?
        if isSlipstreamRecoilRunning {
            let elapsed = now - slipstreamRecoilStartTime
            let u = CGFloat(elapsed / Self.auroraSlipstreamRecoilDuration)
            if u >= 1.0 {
                isSlipstreamRecoilRunning = false
            } else {
                recoilProgress = max(0, u)
            }
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let progress = max(min(1.0, abs(stretch) / 34.0), activePulseOpacity * 0.55)
        applySlipstreamFrame(
            stretchX: stretch,
            progress: progress,
            velocity: stretchVelocity,
            recoilProgress: recoilProgress,
            recoilDir: slipstreamRecoilDir
        )
        CATransaction.commit()

        let settled = abs(stretch) < 0.05 && abs(stretchVelocity) < 0.05 && !isSlipstreamRecoilRunning
        if settled {
            finishSpringAnimation()
        }
    }

    private func finishSpringAnimation() {
        stopDisplayLink()
        isSpringRunning = false
        isSlipstreamRecoilRunning = false
        stretch = 0
        stretchVelocity = 0
        dragVelocity = 0
        lastDragTimestamp = 0
        activePulseOpacity = 0

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        auroraGlowContainerLayer.opacity = 0
        auroraGlowMask.path = nil
        auroraGlowMask.shadowRadius = Self.defaultGlowRadius
        doubleTapSheenLayer.opacity = 0
        doubleTapSheenLayer.path = nil
        doubleTapSheenLayer.lineWidth = Self.contourLineWidth
        updateWaveLayers(stretchX: 0, progress: 0)
        CATransaction.commit()

        if !isHovering && !isDragging && !isSpaceTransitionActive {
            animateHoverOpacity(to: 0.0, duration: 0.22, removeOnComplete: true)
        } else if isHovering || isSpaceTransitionActive {
            animateHoverOpacity(to: 0.94, duration: 0.18, removeOnComplete: false)
        }
    }
}
