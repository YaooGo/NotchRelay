#!/usr/bin/env swift
import AppKit
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: make-icon.swift <output-png-path> [source-image-path]\n", stderr)
    exit(1)
}

let outputPath = CommandLine.arguments[1]
let scriptURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
let repoRoot = scriptURL.deletingLastPathComponent().deletingLastPathComponent()
let defaultSource = repoRoot.appendingPathComponent("macos/Assets/AppIconSource.png").path
let sourcePath = CommandLine.arguments.count >= 3 ? CommandLine.arguments[2] : defaultSource

let size = CGSize(width: 1024, height: 1024)
let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: Int(size.width),
    pixelsHigh: Int(size.height),
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
)!
rep.size = size

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

guard let ctx = NSGraphicsContext.current?.cgContext else {
    fputs("Failed to create CGContext\n", stderr)
    exit(1)
}

ctx.clear(CGRect(origin: .zero, size: size))

// Official Apple macOS Icon Grid: 824x824 continuous squircle centered in 1024x1024 canvas
let inset: CGFloat = 100
let cardRect = CGRect(x: inset, y: inset, width: size.width - inset * 2, height: size.height - inset * 2)
let squircle = NSBezierPath(roundedRect: cardRect, xRadius: 186, yRadius: 186)

// Subtle Apple HIG ambient drop shadow behind the squircle
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 34, color: NSColor(white: 0.0, alpha: 0.34).cgColor)
NSColor.black.setFill()
squircle.fill()
ctx.restoreGState()

// Clip to the Apple squircle and draw the high-resolution Liquid Glass icon artwork
ctx.saveGState()
squircle.addClip()

if let srcImage = NSImage(contentsOfFile: sourcePath),
   let cgSrc = srcImage.cgImage(forProposedRect: nil, context: nil, hints: nil) {
    ctx.interpolationQuality = .high
    ctx.draw(cgSrc, in: cardRect)
} else {
    // Fallback procedural obsidian-to-sky gradient if master asset is missing
    let bgColors = [
        NSColor(calibratedRed: 0.03, green: 0.06, blue: 0.14, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.02, green: 0.58, blue: 0.78, alpha: 1.0).cgColor
    ] as CFArray
    if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: bgColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            gradient,
            start: CGPoint(x: size.width / 2, y: cardRect.maxY),
            end: CGPoint(x: size.width / 2, y: cardRect.minY),
            options: []
        )
    }
}

// Delicate inner specular rim bevel so the icon pops on both Light & Dark macOS Docks
let innerBorderRect = cardRect.insetBy(dx: 3, dy: 3)
let innerSquircle = NSBezierPath(roundedRect: innerBorderRect, xRadius: 183, yRadius: 183)
innerSquircle.lineWidth = 6
NSColor(white: 1.0, alpha: 0.18).setStroke()
innerSquircle.stroke()
ctx.restoreGState()

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else {
    fputs("Failed to encode PNG\n", stderr)
    exit(1)
}

do {
    try png.write(to: URL(fileURLWithPath: outputPath))
} catch {
    fputs("Failed to write icon PNG: \(error)\n", stderr)
    exit(1)
}
