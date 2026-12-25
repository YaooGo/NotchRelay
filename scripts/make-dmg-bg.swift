#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

// Generates a crisp macOS DMG installer background image inspired by
// playful sticker-pointer target design, tailored to NotchRelay's brand
// palette and emblems (AGY, Codex, Claude, Waveform, Dynamic Island, Quota).
//
// Usage:
//   make-dmg-bg.swift <output-png-path> [--scale 1|2] [--preview <app-icon-png>]

struct CLIOptions {
    var outputPath: String
    var scale: CGFloat = 2.0
    var previewAppIconPath: String?
}

func parseArgs() -> CLIOptions {
    let args = Array(CommandLine.arguments.dropFirst())
    guard let out = args.first, !out.hasPrefix("--") else {
        fputs("Usage: make-dmg-bg.swift <output-png-path> [--scale 1|2] [--preview <app-icon-png>]\n", stderr)
        exit(1)
    }
    var opts = CLIOptions(outputPath: out)
    var i = 1
    while i < args.count {
        switch args[i] {
        case "--scale":
            if i + 1 < args.count, let v = Double(args[i + 1]), v > 0 {
                opts.scale = CGFloat(v)
                i += 2
            } else {
                fputs("Invalid --scale value\n", stderr)
                exit(1)
            }
        case "--preview":
            if i + 1 < args.count {
                opts.previewAppIconPath = args[i + 1]
                i += 2
            } else {
                fputs("Missing --preview path\n", stderr)
                exit(1)
            }
        default:
            fputs("Unknown argument: \(args[i])\n", stderr)
            exit(1)
        }
    }
    return opts
}

enum BadgeEmblem {
    case waveform       // NotchRelay 3-bar icon
    case codexBlossom   // OpenAI / Codex 6-petal blossom
    case quotaRing      // Circular quota gauge arc
    case claudeStar     // Claude 8-ray starburst
    case dynamicIsland  // MacBook Dynamic Island pill
    case agySparkle     // Antigravity 4-point sparkle
}

struct OrbitBadge {
    let center: CGPoint       // in top-left logical points (660 x 420)
    let colorTop: NSColor
    let colorBottom: NSColor
    let emblem: BadgeEmblem
    let radius: CGFloat
}

func srgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1.0) -> NSColor {
    NSColor(srgbRed: r / 255.0, green: g / 255.0, blue: b / 255.0, alpha: a)
}

/// Returns a rounded-corner triangle pointing along +X with tip at (tipX, 0)
/// and base at (baseX, +/- halfWidth).
func makeRoundedPointerPath(tipX: CGFloat, baseX: CGFloat, halfWidth: CGFloat, cornerRadius: CGFloat) -> CGPath {
    let p0 = CGPoint(x: tipX, y: 0)
    let p1 = CGPoint(x: baseX, y: halfWidth)
    let p2 = CGPoint(x: baseX, y: -halfWidth)
    let pts = [p0, p1, p2]

    let path = CGMutablePath()
    for idx in 0..<3 {
        let prev = pts[(idx + 2) % 3]
        let curr = pts[idx]
        let next = pts[(idx + 1) % 3]

        let v1 = CGPoint(x: prev.x - curr.x, y: prev.y - curr.y)
        let v2 = CGPoint(x: next.x - curr.x, y: next.y - curr.y)
        let len1 = hypot(v1.x, v1.y)
        let len2 = hypot(v2.x, v2.y)
        let r = min(cornerRadius, len1 * 0.36, len2 * 0.36)

        let start = CGPoint(x: curr.x + v1.x / len1 * r, y: curr.y + v1.y / len1 * r)
        let end = CGPoint(x: curr.x + v2.x / len2 * r, y: curr.y + v2.y / len2 * r)

        if idx == 0 {
            path.move(to: start)
        } else {
            path.addLine(to: start)
        }
        path.addQuadCurve(to: end, control: curr)
    }
    path.closeSubpath()
    return path
}

func drawEmblem(_ emblem: BadgeEmblem, in ctx: CGContext, radius: CGFloat) {
    ctx.saveGState()
    let white = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.96).cgColor
    ctx.setStrokeColor(white)
    ctx.setFillColor(white)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)

    switch emblem {
    case .waveform:
        // NotchRelay's signature 3 vertical pill bars (short, tall, medium)
        let barW = radius * 0.25
        let gap = radius * 0.36
        let heights: [(CGFloat, CGFloat)] = [
            (-gap, radius * 0.56),
            (0, radius * 1.06),
            (gap, radius * 0.74)
        ]
        for (x, h) in heights {
            let rect = CGRect(x: x - barW / 2, y: -h / 2, width: barW, height: h)
            let p = CGPath(roundedRect: rect, cornerWidth: barW / 2, cornerHeight: barW / 2, transform: nil)
            ctx.addPath(p)
            ctx.fillPath()
        }

    case .agySparkle:
        // 4-point Antigravity sparkle (filled with crisp curves)
        let r = radius * 0.58
        let inner = r * 0.28
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 0, y: -r))
        p.addQuadCurve(to: CGPoint(x: r, y: 0), control: CGPoint(x: inner, y: -inner))
        p.addQuadCurve(to: CGPoint(x: 0, y: r), control: CGPoint(x: inner, y: inner))
        p.addQuadCurve(to: CGPoint(x: -r, y: 0), control: CGPoint(x: -inner, y: inner))
        p.addQuadCurve(to: CGPoint(x: 0, y: -r), control: CGPoint(x: -inner, y: -inner))
        p.closeSubpath()
        ctx.addPath(p)
        ctx.fillPath()

    case .codexBlossom:
        // 6-fold interlocking hexagonal blossom (matches ThemePalette.OpenAIBlossomShape)
        let a: CGFloat = 0.22
        let r: CGFloat = 0.38
        let yc: CGFloat = 0.42
        let xc = -a + r

        let c60: CGFloat = 0.5
        let s60: CGFloat = sqrt(3.0) / 2.0
        let c1x = xc * c60 + yc * s60
        let c1y = -xc * s60 + yc * c60

        let dx = c1x - xc
        let dy = c1y - yc
        let dist = hypot(dx, dy)
        let dirAngle = atan2(dy, dx)
        let halfChordAngle = acos(min(1.0, max(-1.0, dist / (2.0 * r))))
        let endAngle = dirAngle + halfChordAngle

        let outer = hypot(xc, yc) + r
        let sc = (radius * 0.62) / outer

        let blossom = CGMutablePath()
        for k in 0..<6 {
            let ang = -CGFloat(k) * (.pi / 3.0)
            var t = CGAffineTransform.identity
            t = t.scaledBy(x: sc, y: -sc)
            t = t.rotated(by: ang)

            let sub = CGMutablePath()
            sub.move(to: CGPoint(x: -a, y: -a / sqrt(3.0)))
            sub.addLine(to: CGPoint(x: -a, y: yc))
            sub.addArc(
                center: CGPoint(x: xc, y: yc),
                radius: r,
                startAngle: .pi,
                endAngle: endAngle,
                clockwise: true
            )
            blossom.addPath(sub, transform: t)
        }
        ctx.setLineWidth(max(1.4, radius * 0.115))
        ctx.addPath(blossom)
        ctx.strokePath()

    case .claudeStar:
        // Crisp 8-ray Claude starburst
        let r = radius * 0.54
        ctx.setLineWidth(max(1.9, radius * 0.155))
        for i in 0..<4 {
            let angle = CGFloat(i) * (.pi / 4.0)
            let dx = cos(angle) * r
            let dy = sin(angle) * r
            ctx.move(to: CGPoint(x: -dx, y: -dy))
            ctx.addLine(to: CGPoint(x: dx, y: dy))
        }
        ctx.strokePath()

    case .dynamicIsland:
        // Sleek Dynamic Island capsule with glowing status dot & mini gauge bar
        let w = radius * 1.18
        let h = radius * 0.56
        let pill = CGRect(x: -w / 2, y: -h / 2, width: w, height: h)
        let pillPath = CGPath(roundedRect: pill, cornerWidth: h / 2, cornerHeight: h / 2, transform: nil)
        ctx.setLineWidth(max(1.7, radius * 0.13))
        ctx.addPath(pillPath)
        ctx.strokePath()

        // Left glowing indicator dot inside the pill
        let dotR = h * 0.20
        ctx.fillEllipse(in: CGRect(x: -w * 0.24 - dotR, y: -dotR, width: dotR * 2, height: dotR * 2))

        // Right micro activity bar inside the pill
        let barW = w * 0.30
        let barH = h * 0.24
        let barRect = CGRect(x: w * 0.02, y: -barH / 2, width: barW, height: barH)
        let barPath = CGPath(roundedRect: barRect, cornerWidth: barH / 2, cornerHeight: barH / 2, transform: nil)
        ctx.addPath(barPath)
        ctx.fillPath()

    case .quotaRing:
        // Live quota ring gauge (subtle track + bright 75% progress arc)
        let ringR = radius * 0.48
        let lw = max(2.1, radius * 0.17)
        ctx.setLineWidth(lw)

        ctx.setStrokeColor(NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.30).cgColor)
        ctx.addArc(center: .zero, radius: ringR, startAngle: 0, endAngle: .pi * 2, clockwise: false)
        ctx.strokePath()

        ctx.setStrokeColor(white)
        let startAngle = -CGFloat.pi * 0.5
        let endAngle = startAngle + CGFloat.pi * 1.48
        ctx.addArc(center: .zero, radius: ringR, startAngle: startAngle, endAngle: endAngle, clockwise: false)
        ctx.strokePath()

        // Center micro dot
        let dotR = radius * 0.11
        ctx.fillEllipse(in: CGRect(x: -dotR, y: -dotR, width: dotR * 2, height: dotR * 2))
    }

    ctx.restoreGState()
}

func drawOrbitBadge(_ badge: OrbitBadge, target: CGPoint, in ctx: CGContext) {
    let angle = atan2(target.y - badge.center.y, target.x - badge.center.x)
    let r = badge.radius
    let stickerBorder: CGFloat = 3.2
    let gap: CGFloat = 3.5
    let arrowLength: CGFloat = 15.5
    let arrowHalfW: CGFloat = 9.4

    let circleRect = CGRect(x: -r, y: -r, width: r * 2, height: r * 2)
    let pointerPath = makeRoundedPointerPath(
        tipX: r + gap + arrowLength,
        baseX: r + gap,
        halfWidth: arrowHalfW,
        cornerRadius: 2.6
    )

    // 1) Unified white die-cut sticker backing + soft ambient shadow
    ctx.saveGState()
    ctx.translateBy(x: badge.center.x, y: badge.center.y)
    ctx.setShadow(
        offset: CGSize(width: 0, height: -2.5), // device space: negative Y casts shadow downward
        blur: 9.0,
        color: NSColor(srgbRed: 0.08, green: 0.14, blue: 0.24, alpha: 0.16).cgColor
    )
    ctx.beginTransparencyLayer(auxiliaryInfo: nil)
    ctx.saveGState()
    ctx.rotate(by: angle)

    let white = NSColor.white.cgColor
    ctx.setFillColor(white)
    ctx.setStrokeColor(white)
    ctx.setLineJoin(.round)
    ctx.setLineCap(.round)

    let outerCircleRect = circleRect.insetBy(dx: -stickerBorder, dy: -stickerBorder)
    ctx.fillEllipse(in: outerCircleRect)

    ctx.addPath(pointerPath)
    ctx.fillPath()
    ctx.setLineWidth(stickerBorder * 2.0)
    ctx.addPath(pointerPath)
    ctx.strokePath()

    ctx.restoreGState()
    ctx.endTransparencyLayer()
    ctx.restoreGState()

    // 2) Colored badge body (circle + directional pointer) with subtle sheen gradient
    ctx.saveGState()
    ctx.translateBy(x: badge.center.x, y: badge.center.y)
    ctx.rotate(by: angle)

    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    let gradColors = [badge.colorTop.cgColor, badge.colorBottom.cgColor] as CFArray
    let gradient = CGGradient(colorsSpace: colorSpace, colors: gradColors, locations: [0.0, 1.0])

    // Fill circle with gradient
    ctx.saveGState()
    ctx.addEllipse(in: circleRect)
    ctx.clip()
    if let gradient {
        // Draw gradient in upright screen direction by rotating back inside clip
        ctx.rotate(by: -angle)
        ctx.drawLinearGradient(
            gradient,
            start: CGPoint(x: 0, y: -r),
            end: CGPoint(x: 0, y: r),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
    } else {
        ctx.setFillColor(badge.colorTop.cgColor)
        ctx.fill(circleRect)
    }
    ctx.restoreGState()

    // Fill pointer triangle with matching color
    ctx.saveGState()
    ctx.addPath(pointerPath)
    ctx.clip()
    if let gradient {
        ctx.drawLinearGradient(
            gradient,
            start: CGPoint(x: r + gap, y: -arrowHalfW),
            end: CGPoint(x: r + gap + arrowLength, y: arrowHalfW),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
    } else {
        ctx.setFillColor(badge.colorBottom.cgColor)
        ctx.addPath(pointerPath)
        ctx.fillPath()
    }
    ctx.restoreGState()

    ctx.restoreGState()

    // 3) Crisp upright white vector emblem centered in the badge circle
    ctx.saveGState()
    ctx.translateBy(x: badge.center.x, y: badge.center.y)
    drawEmblem(badge.emblem, in: ctx, radius: r)
    ctx.restoreGState()
}

func drawPreviewMockup(in ctx: CGContext, appPos: CGPoint, appsPos: CGPoint, appIconPath: String) {
    // Draws Finder-like NotchRelay.app + Applications icons ONLY when --preview is passed
    let iconSize: CGFloat = 128

    // App icon
    if let img = NSImage(contentsOfFile: appIconPath),
       let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) {
        ctx.saveGState()
        // Flip back for CGImage draw inside flipped context
        ctx.translateBy(x: appPos.x, y: appPos.y)
        ctx.scaleBy(x: 1, y: -1)
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(x: -iconSize / 2, y: -iconSize / 2, width: iconSize, height: iconSize))
        ctx.restoreGState()
    }

    // macOS Applications folder icon from system
    let appsFolderIcon = NSWorkspace.shared.icon(forFile: "/Applications")
    var rect = NSRect(x: 0, y: 0, width: iconSize, height: iconSize)
    if let cg = appsFolderIcon.cgImage(forProposedRect: &rect, context: nil, hints: nil) {
        ctx.saveGState()
        ctx.translateBy(x: appsPos.x, y: appsPos.y)
        ctx.scaleBy(x: 1, y: -1)
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(x: -iconSize / 2, y: -iconSize / 2, width: iconSize, height: iconSize))
        ctx.restoreGState()
    }

    // Finder labels (unflip vertically so NSAttributedString renders right-side up)
    let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 13, weight: .regular),
        .foregroundColor: NSColor(srgbRed: 0.12, green: 0.13, blue: 0.15, alpha: 1.0)
    ]
    for (title, pos) in [("NotchRelay", appPos), ("Applications", appsPos)] {
        let str = NSAttributedString(string: title, attributes: attrs)
        let sz = str.size()
        ctx.saveGState()
        ctx.translateBy(x: pos.x - sz.width / 2, y: pos.y + iconSize / 2 + 6 + sz.height)
        ctx.scaleBy(x: 1, y: -1)
        str.draw(at: .zero)
        ctx.restoreGState()
    }
}

let opts = parseArgs()
let logicalWidth: CGFloat = 660
let logicalHeight: CGFloat = 420
let pixelWidth = Int(round(logicalWidth * opts.scale))
let pixelHeight = Int(round(logicalHeight * opts.scale))

guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: pixelWidth,
    pixelsHigh: pixelHeight,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .calibratedRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
) else {
    fputs("Failed to create NSBitmapImageRep\n", stderr)
    exit(1)
}
// Crucial: setting rep.size to logical points embeds exact 72 / 144 DPI metadata
rep.size = CGSize(width: logicalWidth, height: logicalHeight)

guard let nsCtx = NSGraphicsContext(bitmapImageRep: rep) else {
    fputs("Failed to create NSGraphicsContext\n", stderr)
    exit(1)
}

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = nsCtx
let ctx = nsCtx.cgContext

// Use top-left coordinate system (matching Finder icon coordinates)
ctx.translateBy(x: 0, y: logicalHeight)
ctx.scaleBy(x: 1, y: -1)

// 1) Crisp pure white gallery canvas (matches native macOS Light Finder aesthetic)
ctx.setFillColor(NSColor.white.cgColor)
ctx.fill(CGRect(x: 0, y: 0, width: logicalWidth, height: logicalHeight))

// Ultra-delicate cool radial aura behind Applications to anchor the drop zone
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
let appCenter = CGPoint(x: 170, y: 200)
let appsCenter = CGPoint(x: 446, y: 200)
if let aura = CGGradient(
    colorsSpace: colorSpace,
    colors: [
        srgb(5, 147, 198, 0.042).cgColor,
        srgb(216, 57, 149, 0.014).cgColor,
        srgb(255, 255, 255, 0.0).cgColor
    ] as CFArray,
    locations: [0.0, 0.55, 1.0]
) {
    ctx.drawRadialGradient(
        aura,
        startCenter: appsCenter,
        startRadius: 20,
        endCenter: appsCenter,
        endRadius: 195,
        options: []
    )
}

// 2) Six NotchRelay-themed sticker pointer badges orbiting Applications
let badges: [OrbitBadge] = [
    // Top (~11:45): NotchRelay Hot Pink — 3-bar waveform
    OrbitBadge(
        center: CGPoint(x: 434, y: 56),
        colorTop: srgb(232, 68, 162),
        colorBottom: srgb(212, 46, 138),
        emblem: .waveform,
        radius: 15.5
    ),
    // Top-Right (~2:00): Codex Mint Teal — OpenAI blossom
    OrbitBadge(
        center: CGPoint(x: 582, y: 110),
        colorTop: srgb(45, 196, 174),
        colorBottom: srgb(24, 168, 149),
        emblem: .codexBlossom,
        radius: 15.5
    ),
    // Bottom-Right (~4:15): Quota Royal Blue — circular gauge
    OrbitBadge(
        center: CGPoint(x: 578, y: 298),
        colorTop: srgb(68, 138, 255),
        colorBottom: srgb(44, 108, 236),
        emblem: .quotaRing,
        radius: 15.5
    ),
    // Bottom (~6:15): Claude Warm Coral — 8-ray starburst
    OrbitBadge(
        center: CGPoint(x: 434, y: 358),
        colorTop: srgb(246, 124, 62),
        colorBottom: srgb(228, 92, 42),
        emblem: .claudeStar,
        radius: 15.5
    ),
    // Bottom-Left (~7:45): Dynamic Island Vivid Violet — capsule pill
    OrbitBadge(
        center: CGPoint(x: 314, y: 300),
        colorTop: srgb(148, 96, 252),
        colorBottom: srgb(118, 66, 234),
        emblem: .dynamicIsland,
        radius: 15.5
    ),
    // Top-Left (~10:15): Antigravity Sky Blue — 4-point sparkle
    OrbitBadge(
        center: CGPoint(x: 314, y: 106),
        colorTop: srgb(24, 172, 224),
        colorBottom: srgb(5, 142, 194),
        emblem: .agySparkle,
        radius: 15.5
    )
]

for badge in badges {
    drawOrbitBadge(badge, target: appsCenter, in: ctx)
}

if let previewIcon = opts.previewAppIconPath {
    drawPreviewMockup(
        in: ctx,
        appPos: appCenter,
        appsPos: appsCenter,
        appIconPath: previewIcon
    )
}

NSGraphicsContext.restoreGraphicsState()

guard let pngData = rep.representation(using: .png, properties: [:]) else {
    fputs("Failed to encode PNG\n", stderr)
    exit(1)
}

do {
    let url = URL(fileURLWithPath: opts.outputPath)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try pngData.write(to: url)
} catch {
    fputs("Failed to write PNG: \(error)\n", stderr)
    exit(1)
}
