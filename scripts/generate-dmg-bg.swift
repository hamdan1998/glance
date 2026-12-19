#!/usr/bin/env swift
import AppKit
import CoreGraphics

// Generates the Retina macOS DMG installer background (1280x800 @2x for a 640x400 Finder window)
guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate-dmg-bg.swift <output-png-path>\n", stderr)
    exit(1)
}

let outPath = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: outPath.deletingLastPathComponent(), withIntermediateDirectories: true)

let w = 1280
let h = 800
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(
    data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
    space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
)!
ctx.setAllowsAntialiasing(true)
ctx.setShouldAntialias(true)
ctx.interpolationQuality = .high

// Deep midnight obsidian gradient background
let bg = CGGradient(
    colorsSpace: cs,
    colors: [
        CGColor(red: 0.068, green: 0.082, blue: 0.128, alpha: 1.0),
        CGColor(red: 0.036, green: 0.044, blue: 0.072, alpha: 1.0)
    ] as CFArray,
    locations: [0.0, 1.0]
)!
ctx.drawLinearGradient(bg, start: CGPoint(x: 0, y: CGFloat(h)), end: CGPoint(x: CGFloat(w), y: 0), options: [])

// Subtle top-center studio blue glow
let glow = CGGradient(
    colorsSpace: cs,
    colors: [
        CGColor(red: 0.22, green: 0.58, blue: 1.0, alpha: 0.16),
        CGColor(red: 0.22, green: 0.58, blue: 1.0, alpha: 0.0)
    ] as CFArray,
    locations: [0.0, 1.0]
)!
ctx.drawRadialGradient(
    glow,
    startCenter: CGPoint(x: CGFloat(w) * 0.5, y: CGFloat(h) * 0.78),
    startRadius: 0,
    endCenter: CGPoint(x: CGFloat(w) * 0.5, y: CGFloat(h) * 0.78),
    endRadius: 520,
    options: []
)

// Subtle glass drop-zone rings around left (Glance.app at 175, 220 -> 350, 360 in CG) & right (Applications at 465, 220 -> 930, 360)
let leftSlot = CGRect(x: 350 - 115, y: 360 - 115, width: 230, height: 230)
let rightSlot = CGRect(x: 930 - 115, y: 360 - 115, width: 230, height: 230)
for slot in [leftSlot, rightSlot] {
    let p = CGPath(roundedRect: slot, cornerWidth: 46, cornerHeight: 46, transform: nil)
    ctx.addPath(p)
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.032))
    ctx.fillPath()
    ctx.addPath(p)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.09))
    ctx.setLineWidth(2)
    ctx.strokePath()
}

// Sleek center arrow pointing right (from Glance.app -> Applications)
let arrowY: CGFloat = 360
ctx.saveGState()
ctx.setStrokeColor(CGColor(red: 0.52, green: 0.80, blue: 1.0, alpha: 0.78))
ctx.setLineWidth(6)
ctx.setLineCap(.round)
ctx.setLineJoin(.round)
ctx.move(to: CGPoint(x: 540, y: arrowY))
ctx.addLine(to: CGPoint(x: 735, y: arrowY))
ctx.move(to: CGPoint(x: 705, y: arrowY + 26))
ctx.addLine(to: CGPoint(x: 738, y: arrowY))
ctx.addLine(to: CGPoint(x: 705, y: arrowY - 26))
ctx.strokePath()
ctx.restoreGState()

// Crisp NSGraphicsContext text drawing
let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = nsCtx

func drawCentered(_ text: String, y: CGFloat, font: NSFont, color: NSColor) {
    let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
    let str = NSAttributedString(string: text, attributes: attrs)
    let sz = str.size()
    str.draw(at: NSPoint(x: (CGFloat(w) - sz.width) / 2, y: y))
}

drawCentered(
    "Install Glance",
    y: 660,
    font: NSFont.systemFont(ofSize: 44, weight: .semibold),
    color: NSColor(white: 1.0, alpha: 0.94)
)
drawCentered(
    "Drag Glance into Applications, then launch it from Spotlight or Applications",
    y: 610,
    font: NSFont.systemFont(ofSize: 22, weight: .regular),
    color: NSColor(white: 1.0, alpha: 0.56)
)
drawCentered(
    "macOS 14+  ·  USB-C & Wireless Wi-Fi  ·  120 Hz Metal",
    y: 78,
    font: NSFont.systemFont(ofSize: 19, weight: .medium),
    color: NSColor(red: 0.55, green: 0.80, blue: 1.0, alpha: 0.62)
)

NSGraphicsContext.restoreGraphicsState()

let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
rep.size = NSSize(width: 640, height: 400) // Set 144 DPI (@2x) metadata for Finder DMG!
try rep.representation(using: .png, properties: [:])!.write(to: outPath)
print("Generated DMG background at \(outPath.path)")
