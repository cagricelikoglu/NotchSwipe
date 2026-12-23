#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

// Generates Resources/AppIcon.icns (and optional PNG preview) using pure AppKit & CoreGraphics.
// Design language: Mercury Chrome / Liquid Titanium on Liquid Obsidian (matches NotchVisualLayer).

let scriptURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
let repoRoot = scriptURL.deletingLastPathComponent().deletingLastPathComponent()
let outputICNS = repoRoot.appendingPathComponent("Resources/AppIcon.icns")

func parseArgumentValue(_ flag: String) -> String? {
    guard let idx = CommandLine.arguments.firstIndex(of: flag),
          idx + 1 < CommandLine.arguments.count else {
        return nil
    }
    return CommandLine.arguments[idx + 1]
}

/// Builds a continuous-curvature macOS squircle path (superellipse-inspired cubic Bézier).
func makeSquirclePath(in rect: CGRect, cornerRatio: CGFloat = 0.2237) -> CGPath {
    let s = min(rect.width, rect.height)
    let r = s * cornerRatio
    let k = r * 1.28
    let c = k * 0.56

    let x0 = rect.minX
    let y0 = rect.minY
    let x1 = rect.maxX
    let y1 = rect.maxY

    let p = CGMutablePath()
    p.move(to: CGPoint(x: x0 + k, y: y0))
    p.addLine(to: CGPoint(x: x1 - k, y: y0))
    p.addCurve(
        to: CGPoint(x: x1, y: y0 + k),
        control1: CGPoint(x: x1 - k + c, y: y0),
        control2: CGPoint(x: x1, y: y0 + k - c)
    )
    p.addLine(to: CGPoint(x: x1, y: y1 - k))
    p.addCurve(
        to: CGPoint(x: x1 - k, y: y1),
        control1: CGPoint(x: x1, y: y1 - k + c),
        control2: CGPoint(x: x1 - k + c, y: y1)
    )
    p.addLine(to: CGPoint(x: x0 + k, y: y1))
    p.addCurve(
        to: CGPoint(x: x0, y: y1 - k),
        control1: CGPoint(x: x0 + k - c, y: y1),
        control2: CGPoint(x: x0, y: y1 - k + c)
    )
    p.addLine(to: CGPoint(x: x0, y: y0 + k))
    p.addCurve(
        to: CGPoint(x: x0 + k, y: y0),
        control1: CGPoint(x: x0, y: y0 + k - c),
        control2: CGPoint(x: x0 + k - c, y: y0)
    )
    p.closeSubpath()
    return p
}

func renderIcon(logicalSize: Int, scaleFactor: Int) -> Data {
    let pixelSize = logicalSize * scaleFactor
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: logicalSize, height: logicalSize)

    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = context
    let cg = context.cgContext
    cg.setAllowsAntialiasing(true)
    cg.setShouldAntialias(true)
    cg.interpolationQuality = .high

    let scale = CGFloat(logicalSize) / 1024.0
    cg.scaleBy(x: scale, y: scale)

    let colorSpace = CGColorSpaceCreateDeviceRGB()

    // Mercury Chrome / Liquid Titanium palette (exact match to NotchVisualLayer)
    let pureWhite = NSColor(srgbRed: 1.000, green: 1.000, blue: 1.000, alpha: 1.0).cgColor     // #FFFFFF
    let mercuryMist = NSColor(srgbRed: 0.973, green: 0.980, blue: 0.988, alpha: 1.0).cgColor   // #F8FAFC
    let silverMist = NSColor(srgbRed: 0.886, green: 0.910, blue: 0.941, alpha: 1.0).cgColor    // #E2E8F0
    let brushedChrome = NSColor(srgbRed: 0.796, green: 0.835, blue: 0.882, alpha: 1.0).cgColor // #CBD5E1
    let slateTitanium = NSColor(srgbRed: 0.580, green: 0.639, blue: 0.722, alpha: 1.0).cgColor // #94A3B8

    // Authentic macOS squircle canvas (824x824 centered inside 1024x1024)
    let tileRect = CGRect(x: 100, y: 100, width: 824, height: 824)
    let tilePath = makeSquirclePath(in: tileRect)

    // 1. Soft grounded drop shadow
    cg.saveGState()
    cg.setShadow(
        offset: CGSize(width: 0, height: -18),
        blur: 34,
        color: NSColor.black.withAlphaComponent(0.42).cgColor
    )
    cg.addPath(tilePath)
    cg.setFillColor(NSColor(srgbRed: 0.045, green: 0.050, blue: 0.068, alpha: 1.0).cgColor)
    cg.fillPath()
    cg.restoreGState()

    // Clip all interior layers to squircle tile
    cg.saveGState()
    cg.addPath(tilePath)
    cg.clip()

    // 2. Deep Space Black / Liquid Obsidian anodized metallic backdrop
    let bgColors = [
        NSColor(srgbRed: 0.118, green: 0.132, blue: 0.165, alpha: 1.0).cgColor, // #1E222A
        NSColor(srgbRed: 0.058, green: 0.065, blue: 0.086, alpha: 1.0).cgColor, // #0F1116
        NSColor(srgbRed: 0.025, green: 0.028, blue: 0.040, alpha: 1.0).cgColor  // #06070A
    ] as CFArray
    if let bgGradient = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 0.52, 1.0]) {
        cg.drawLinearGradient(
            bgGradient,
            start: CGPoint(x: 512, y: tileRect.maxY),
            end: CGPoint(x: 512, y: tileRect.minY),
            options: []
        )
    }

    // 3. Subtle overhead Mercury Chrome studio sheen behind the notch horizon
    let ambientGlowColors = [
        NSColor(srgbRed: 0.973, green: 0.980, blue: 0.988, alpha: 0.16).cgColor,
        NSColor(srgbRed: 0.796, green: 0.835, blue: 0.882, alpha: 0.07).cgColor,
        NSColor(srgbRed: 0.580, green: 0.639, blue: 0.722, alpha: 0.00).cgColor
    ] as CFArray
    if let ambientGlow = CGGradient(colorsSpace: colorSpace, colors: ambientGlowColors, locations: [0.0, 0.45, 1.0]) {
        cg.drawRadialGradient(
            ambientGlow,
            startCenter: CGPoint(x: 512, y: 780),
            startRadius: 0,
            endCenter: CGPoint(x: 512, y: 710),
            endRadius: 440,
            options: [.drawsBeforeStartLocation]
        )
    }

    // 4. Inner MacBook display bezel viewport (optically centered inside squircle)
    let screenRect = CGRect(x: 168, y: 236, width: 688, height: 552)
    let screenPath = CGPath(roundedRect: screenRect, cornerWidth: 54, cornerHeight: 54, transform: nil)

    cg.saveGState()
    cg.addPath(screenPath)
    cg.clip()

    let screenFillColors = [
        NSColor(srgbRed: 0.095, green: 0.106, blue: 0.135, alpha: 1.0).cgColor,
        NSColor(srgbRed: 0.052, green: 0.058, blue: 0.078, alpha: 1.0).cgColor
    ] as CFArray
    if let screenGrad = CGGradient(colorsSpace: colorSpace, colors: screenFillColors, locations: [0.0, 1.0]) {
        cg.drawLinearGradient(
            screenGrad,
            start: CGPoint(x: 512, y: screenRect.maxY),
            end: CGPoint(x: 512, y: screenRect.minY),
            options: []
        )
    }

    // Soft silver metallic bloom beneath the notch crest inside display glass
    let innerBloomColors = [
        NSColor(srgbRed: 1.000, green: 1.000, blue: 1.000, alpha: 0.17).cgColor,
        NSColor(srgbRed: 0.796, green: 0.835, blue: 0.882, alpha: 0.06).cgColor,
        NSColor(srgbRed: 0.000, green: 0.000, blue: 0.000, alpha: 0.00).cgColor
    ] as CFArray
    if let innerBloom = CGGradient(colorsSpace: colorSpace, colors: innerBloomColors, locations: [0.0, 0.44, 1.0]) {
        cg.drawRadialGradient(
            innerBloom,
            startCenter: CGPoint(x: 512, y: screenRect.maxY - 100),
            startRadius: 0,
            endCenter: CGPoint(x: 512, y: screenRect.maxY - 125),
            endRadius: 300,
            options: [.drawsBeforeStartLocation]
        )
    }

    // 5. Physical MacBook Notch — straight vertical top cut (zero shoulder flare, matches NotchVisualLayer!)
    let notchWidth: CGFloat = 304
    let notchHeight: CGFloat = 108
    let notchMinX = 512 - notchWidth / 2
    let notchMaxX = 512 + notchWidth / 2
    let notchTopY = screenRect.maxY + 2
    let notchBottomY = screenRect.maxY - notchHeight
    let bottomR: CGFloat = 34

    // Closed obsidian notch body
    let notchFillPath = CGMutablePath()
    notchFillPath.move(to: CGPoint(x: notchMinX, y: notchTopY))
    notchFillPath.addLine(to: CGPoint(x: notchMinX, y: notchBottomY + bottomR))
    notchFillPath.addQuadCurve(
        to: CGPoint(x: notchMinX + bottomR, y: notchBottomY),
        control: CGPoint(x: notchMinX, y: notchBottomY)
    )
    notchFillPath.addLine(to: CGPoint(x: notchMaxX - bottomR, y: notchBottomY))
    notchFillPath.addQuadCurve(
        to: CGPoint(x: notchMaxX, y: notchBottomY + bottomR),
        control: CGPoint(x: notchMaxX, y: notchBottomY)
    )
    notchFillPath.addLine(to: CGPoint(x: notchMaxX, y: notchTopY))
    notchFillPath.closeSubpath()

    // Open U-shaped Mercury Chrome contour path (straight vertical cut flush with top bezel)
    let contourOutset: CGFloat = 10
    let cMinX = notchMinX - contourOutset
    let cMaxX = notchMaxX + contourOutset
    let cBottomY = notchBottomY - contourOutset
    let cBottomR = bottomR + contourOutset * 0.85

    let contourPath = CGMutablePath()
    contourPath.move(to: CGPoint(x: cMinX, y: notchTopY))
    contourPath.addLine(to: CGPoint(x: cMinX, y: cBottomY + cBottomR))
    contourPath.addQuadCurve(
        to: CGPoint(x: cMinX + cBottomR, y: cBottomY),
        control: CGPoint(x: cMinX, y: cBottomY)
    )
    contourPath.addLine(to: CGPoint(x: cMaxX - cBottomR, y: cBottomY))
    contourPath.addQuadCurve(
        to: CGPoint(x: cMaxX, y: cBottomY + cBottomR),
        control: CGPoint(x: cMaxX, y: cBottomY)
    )
    contourPath.addLine(to: CGPoint(x: cMaxX, y: notchTopY))

    // 5a. Outward Mercury Chrome metallic glow halo along contour
    cg.saveGState()
    cg.setShadow(
        offset: .zero,
        blur: 34,
        color: NSColor(srgbRed: 0.92, green: 0.95, blue: 1.0, alpha: 0.55).cgColor
    )
    cg.addPath(contourPath)
    cg.setStrokeColor(NSColor(srgbRed: 0.90, green: 0.93, blue: 0.97, alpha: 0.45).cgColor)
    cg.setLineWidth(20)
    cg.setLineCap(.butt)
    cg.setLineJoin(.round)
    cg.strokePath()
    cg.restoreGState()

    // 5b. Crisp Liquid Obsidian notch core fill
    cg.addPath(notchFillPath)
    cg.setFillColor(NSColor(srgbRed: 0.015, green: 0.017, blue: 0.025, alpha: 1.0).cgColor)
    cg.fillPath()

    // 5c. Mercury Chrome contour ribbon (exact palette cycle)
    let mercuryRibbonColors = [
        slateTitanium,
        brushedChrome,
        pureWhite,
        silverMist,
        mercuryMist,
        brushedChrome,
        slateTitanium
    ] as CFArray

    cg.saveGState()
    let strokedContour = contourPath.copy(
        strokingWithWidth: 20,
        lineCap: .butt,
        lineJoin: .round,
        miterLimit: 4
    )
    cg.addPath(strokedContour)
    cg.clip()
    if let ribbonGradient = CGGradient(
        colorsSpace: colorSpace,
        colors: mercuryRibbonColors,
        locations: [0.0, 0.20, 0.42, 0.54, 0.68, 0.84, 1.0]
    ) {
        cg.drawLinearGradient(
            ribbonGradient,
            start: CGPoint(x: cMinX - 10, y: cBottomY),
            end: CGPoint(x: cMaxX + 10, y: cBottomY),
            options: []
        )
    }
    cg.restoreGState()

    // 5d. Tapered liquid-mercury specular crest highlight along the bottom horizontal contour
    let crestPath = CGMutablePath()
    crestPath.move(to: CGPoint(x: cMinX + cBottomR, y: cBottomY))
    crestPath.addLine(to: CGPoint(x: cMaxX - cBottomR, y: cBottomY))
    cg.saveGState()
    let strokedCrest = crestPath.copy(strokingWithWidth: 7.5, lineCap: .round, lineJoin: .round, miterLimit: 4)
    cg.addPath(strokedCrest)
    cg.clip()
    let crestColors = [
        NSColor.white.withAlphaComponent(0.0).cgColor,
        NSColor.white.withAlphaComponent(0.75).cgColor,
        NSColor.white.withAlphaComponent(1.0).cgColor,
        NSColor.white.withAlphaComponent(0.75).cgColor,
        NSColor.white.withAlphaComponent(0.0).cgColor
    ] as CFArray
    if let crestGrad = CGGradient(colorsSpace: colorSpace, colors: crestColors, locations: [0.0, 0.25, 0.5, 0.75, 1.0]) {
        cg.drawLinearGradient(
            crestGrad,
            start: CGPoint(x: cMinX + cBottomR, y: cBottomY),
            end: CGPoint(x: cMaxX - cBottomR, y: cBottomY),
            options: []
        )
    }
    cg.restoreGState()

    // 6. Precision Horizontal Swipe Geometry (optically centered in lower glass)
    let gestureY: CGFloat = 462

    // Subtle dark recessed depth shadow behind swipe glyphs
    let pillRect = CGRect(x: 444, y: gestureY - 15, width: 136, height: 30)
    let pillPath = CGPath(roundedRect: pillRect, cornerWidth: 15, cornerHeight: 15, transform: nil)

    let chevronsPath = CGMutablePath()
    // Left chevron
    chevronsPath.move(to: CGPoint(x: 388, y: gestureY + 46))
    chevronsPath.addLine(to: CGPoint(x: 342, y: gestureY))
    chevronsPath.addLine(to: CGPoint(x: 388, y: gestureY - 46))
    // Right chevron
    chevronsPath.move(to: CGPoint(x: 636, y: gestureY + 46))
    chevronsPath.addLine(to: CGPoint(x: 682, y: gestureY))
    chevronsPath.addLine(to: CGPoint(x: 636, y: gestureY - 46))

    let strokedChevrons = chevronsPath.copy(
        strokingWithWidth: 24,
        lineCap: .round,
        lineJoin: .round,
        miterLimit: 4
    )

    // Soft silver ambient shadow under chevrons & center pill
    cg.saveGState()
    cg.setShadow(
        offset: CGSize(width: 0, height: -4),
        blur: 20,
        color: NSColor(srgbRed: 0.85, green: 0.90, blue: 0.98, alpha: 0.25).cgColor
    )
    cg.addPath(pillPath)
    cg.setFillColor(pureWhite)
    cg.fillPath()
    cg.restoreGState()

    // Fill center tactile pill with top-lit Mercury Chrome sheen
    cg.saveGState()
    cg.addPath(pillPath)
    cg.clip()
    let pillGradColors = [pureWhite, silverMist, brushedChrome] as CFArray
    if let pillGrad = CGGradient(colorsSpace: colorSpace, colors: pillGradColors, locations: [0.0, 0.55, 1.0]) {
        cg.drawLinearGradient(
            pillGrad,
            start: CGPoint(x: 512, y: pillRect.maxY),
            end: CGPoint(x: 512, y: pillRect.minY),
            options: []
        )
    }
    cg.restoreGState()

    // Fill directional chevrons with Liquid Titanium horizontal sheen
    cg.saveGState()
    cg.addPath(strokedChevrons)
    cg.clip()
    let chevronGradColors = [slateTitanium, silverMist, pureWhite, silverMist, slateTitanium] as CFArray
    if let chevronGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: chevronGradColors,
        locations: [0.0, 0.24, 0.50, 0.76, 1.0]
    ) {
        cg.drawLinearGradient(
            chevronGrad,
            start: CGPoint(x: 324, y: gestureY),
            end: CGPoint(x: 700, y: gestureY),
            options: []
        )
    }
    cg.restoreGState()

    cg.restoreGState() // end screenRect clip

    // 7. Machined Liquid Titanium bezel hairline around display viewport
    cg.saveGState()
    let bezelStroke = screenPath.copy(strokingWithWidth: 6, lineCap: .round, lineJoin: .round, miterLimit: 4)
    cg.addPath(bezelStroke)
    cg.clip()
    let bezelRimColors = [
        NSColor(srgbRed: 0.973, green: 0.980, blue: 0.988, alpha: 0.28).cgColor,
        NSColor(srgbRed: 0.796, green: 0.835, blue: 0.882, alpha: 0.14).cgColor,
        NSColor(srgbRed: 0.580, green: 0.639, blue: 0.722, alpha: 0.08).cgColor
    ] as CFArray
    if let bezelGrad = CGGradient(colorsSpace: colorSpace, colors: bezelRimColors, locations: [0.0, 0.5, 1.0]) {
        cg.drawLinearGradient(
            bezelGrad,
            start: CGPoint(x: 512, y: screenRect.maxY),
            end: CGPoint(x: 512, y: screenRect.minY),
            options: []
        )
    }
    cg.restoreGState()

    // 8. Directional top-lit specular outer rim on the macOS squircle tile
    cg.saveGState()
    let rimStroke = tilePath.copy(strokingWithWidth: 5, lineCap: .round, lineJoin: .round, miterLimit: 4)
    cg.addPath(rimStroke)
    cg.clip()
    let tileRimColors = [
        NSColor.white.withAlphaComponent(0.24).cgColor,
        NSColor(srgbRed: 0.796, green: 0.835, blue: 0.882, alpha: 0.10).cgColor,
        NSColor(srgbRed: 0.580, green: 0.639, blue: 0.722, alpha: 0.05).cgColor
    ] as CFArray
    if let tileRimGrad = CGGradient(colorsSpace: colorSpace, colors: tileRimColors, locations: [0.0, 0.45, 1.0]) {
        cg.drawLinearGradient(
            tileRimGrad,
            start: CGPoint(x: 512, y: tileRect.maxY),
            end: CGPoint(x: 512, y: tileRect.minY),
            options: []
        )
    }
    cg.restoreGState()

    cg.restoreGState() // end tilePath clip
    NSGraphicsContext.restoreGraphicsState()

    return rep.representation(using: .png, properties: [:])!
}

let entries: [(type: String, logical: Int, scale: Int)] = [
    ("icp4", 16, 1),
    ("ic11", 16, 2),
    ("icp5", 32, 1),
    ("ic12", 32, 2),
    ("ic07", 128, 1),
    ("ic13", 128, 2),
    ("ic08", 256, 1),
    ("ic14", 256, 2),
    ("ic09", 512, 1),
    ("ic10", 512, 2)
]

func bigEndianUInt32(_ value: UInt32) -> Data {
    var v = value.bigEndian
    return Data(bytes: &v, count: 4)
}

var body = Data()
for entry in entries {
    let png = renderIcon(logicalSize: entry.logical, scaleFactor: entry.scale)
    body.append(entry.type.data(using: .ascii)!)
    body.append(bigEndianUInt32(UInt32(8 + png.count)))
    body.append(png)
}

var icns = Data()
icns.append("icns".data(using: .ascii)!)
icns.append(bigEndianUInt32(UInt32(8 + body.count)))
icns.append(body)

try icns.write(to: outputICNS, options: .atomic)
print("Generated \(outputICNS.path) (\(icns.count) bytes)")

if let pngPath = parseArgumentValue("--export-png") {
    let size = Int(parseArgumentValue("--size") ?? "512") ?? 512
    let pngData = renderIcon(logicalSize: size, scaleFactor: 1)
    let pngURL = URL(fileURLWithPath: pngPath)
    try FileManager.default.createDirectory(
        at: pngURL.deletingLastPathComponent(),
        withIntermediateDirectories: true
    )
    try pngData.write(to: pngURL, options: .atomic)
    print("Exported PNG \(pngURL.path) (\(size)x\(size), \(pngData.count) bytes)")
}
