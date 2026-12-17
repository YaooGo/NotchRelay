#!/usr/bin/env swift
import AppKit
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: make-icon.swift <output-png-path>\n", stderr)
    exit(1)
}

let outputPath = CommandLine.arguments[1]
let size = CGSize(width: 1024, height: 1024)

let image = NSImage(size: size)
image.lockFocus()

guard let ctx = NSGraphicsContext.current?.cgContext else {
    fputs("Failed to create CGContext\n", stderr)
    exit(1)
}

// Outer macOS squircle padding (Apple icon grid ~824x824 centered in 1024x1024)
let inset: CGFloat = 100
let cardRect = CGRect(x: inset, y: inset, width: size.width - inset * 2, height: size.height - inset * 2)
let cardPath = CGPath(roundedRect: cardRect, cornerWidth: 185, cornerHeight: 185, transform: nil)

ctx.saveGState()
ctx.addPath(cardPath)
ctx.clip()

// Deep slate glass gradient backdrop
let bgColors = [
    NSColor(calibratedRed: 0.14, green: 0.16, blue: 0.22, alpha: 1.0).cgColor,
    NSColor(calibratedRed: 0.06, green: 0.07, blue: 0.10, alpha: 1.0).cgColor
] as CFArray
if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: bgColors, locations: [0.0, 1.0]) {
    ctx.drawLinearGradient(
        gradient,
        start: CGPoint(x: size.width / 2, y: cardRect.maxY),
        end: CGPoint(x: size.width / 2, y: cardRect.minY),
        options: []
    )
}

// Subtle top ambient glow
let glowColors = [
    NSColor(calibratedRed: 0.34, green: 0.68, blue: 1.0, alpha: 0.28).cgColor,
    NSColor(calibratedRed: 0.34, green: 0.68, blue: 1.0, alpha: 0.0).cgColor
] as CFArray
if let radial = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: glowColors, locations: [0.0, 1.0]) {
    ctx.drawRadialGradient(
        radial,
        startCenter: CGPoint(x: size.width / 2, y: cardRect.maxY - 60),
        startRadius: 20,
        endCenter: CGPoint(x: size.width / 2, y: cardRect.maxY - 60),
        endRadius: 460,
        options: []
    )
}
ctx.restoreGState()

// Glass specular border
ctx.saveGState()
ctx.addPath(cardPath)
ctx.setStrokeColor(NSColor(white: 1.0, alpha: 0.24).cgColor)
ctx.setLineWidth(8)
ctx.strokePath()
ctx.restoreGState()

// Dynamic Island pill silhouette at top
let pillRect = CGRect(x: 312, y: 690, width: 400, height: 112)
let pillPath = CGPath(roundedRect: pillRect, cornerWidth: 56, cornerHeight: 56, transform: nil)
ctx.saveGState()
ctx.addPath(pillPath)
ctx.setFillColor(NSColor(calibratedRed: 0.02, green: 0.02, blue: 0.03, alpha: 0.92).cgColor)
ctx.fillPath()
ctx.addPath(pillPath)
ctx.setStrokeColor(NSColor(white: 1.0, alpha: 0.16).cgColor)
ctx.setLineWidth(4)
ctx.strokePath()
ctx.restoreGState()

// Three glowing agent dots inside the pill (AGY sky blue, Codex emerald, Claude coral)
let dots: [(CGFloat, NSColor)] = [
    (412, NSColor(calibratedRed: 0.35, green: 0.72, blue: 1.0, alpha: 1.0)),
    (512, NSColor(calibratedRed: 0.22, green: 0.86, blue: 0.58, alpha: 1.0)),
    (612, NSColor(calibratedRed: 0.98, green: 0.60, blue: 0.34, alpha: 1.0))
]
for (cx, color) in dots {
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 20, color: color.withAlphaComponent(0.7).cgColor)
    ctx.setFillColor(color.cgColor)
    ctx.fillEllipse(in: CGRect(x: cx - 22, y: 746 - 22, width: 44, height: 44))
    ctx.restoreGState()
}

// Three frosted quota/relay bars below the pill
let bars: [(CGFloat, CGFloat, NSColor)] = [
    (516, 460, NSColor(calibratedRed: 0.35, green: 0.72, blue: 1.0, alpha: 1.0)),
    (402, 540, NSColor(calibratedRed: 0.22, green: 0.86, blue: 0.58, alpha: 1.0)),
    (288, 360, NSColor(calibratedRed: 0.98, green: 0.60, blue: 0.34, alpha: 1.0))
]
for (y, fillWidth, color) in bars {
    let trackRect = CGRect(x: 232, y: y, width: 560, height: 52)
    let trackPath = CGPath(roundedRect: trackRect, cornerWidth: 26, cornerHeight: 26, transform: nil)
    ctx.saveGState()
    ctx.addPath(trackPath)
    ctx.setFillColor(NSColor(white: 1.0, alpha: 0.12).cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    let fillRect = CGRect(x: 232, y: y, width: fillWidth, height: 52)
    let fillPath = CGPath(roundedRect: fillRect, cornerWidth: 26, cornerHeight: 26, transform: nil)
    ctx.saveGState()
    ctx.addPath(fillPath)
    ctx.setFillColor(color.cgColor)
    ctx.fillPath()
    ctx.restoreGState()
}

image.unlockFocus()

guard let tiff = image.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else {
    fputs("Failed to encode PNG\n", stderr)
    exit(1)
}

do {
    try png.write(to: URL(fileURLWithPath: outputPath))
} catch {
    fputs("Failed to write icon PNG: \(error)\n", stderr)
    exit(1)
}
