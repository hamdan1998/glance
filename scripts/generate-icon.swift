#!/usr/bin/env swift
import AppKit
import CoreGraphics

// Generates a crisp, modern minimal Retina macOS .iconset (16px to 1024px) for Glance
guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate-icon.swift <output-iconset-dir>\n", stderr)
    exit(1)
}

let outDir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

func renderIcon(size: Int) -> Data {
    let s = CGFloat(size)
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!

    ctx.interpolationQuality = .high
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    // Standard Apple HIG macOS squircle geometry (~8.8% margin, 22.4% corner radius)
    let inset = s * 0.088
    let iconRect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let squircleRadius = iconRect.width * 0.224
    let squirclePath = CGPath(roundedRect: iconRect, cornerWidth: squircleRadius, cornerHeight: squircleRadius, transform: nil)

    // Soft outer elevation shadow
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.018),
        blur: s * 0.044,
        color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.42)
    )
    ctx.addPath(squirclePath)
    ctx.setFillColor(CGColor(red: 0.05, green: 0.06, blue: 0.10, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // Clip all icon artwork cleanly inside the macOS squircle
    ctx.saveGState()
    ctx.addPath(squirclePath)
    ctx.clip()

    // 1. Matte Midnight Obsidian-Slate Backdrop
    let bgGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            CGColor(red: 0.095, green: 0.125, blue: 0.195, alpha: 1.0),
            CGColor(red: 0.048, green: 0.062, blue: 0.102, alpha: 1.0),
            CGColor(red: 0.028, green: 0.036, blue: 0.062, alpha: 1.0)
        ] as CFArray,
        locations: [0.0, 0.55, 1.0]
    )!
    ctx.drawLinearGradient(
        bgGrad,
        start: CGPoint(x: s * 0.22, y: s * 0.94),
        end: CGPoint(x: s * 0.78, y: s * 0.06),
        options: []
    )

    // 2. Quiet Ambient Top-Right Studio Luminance
    let ambientGlow = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            CGColor(red: 0.24, green: 0.66, blue: 1.0, alpha: 0.24),
            CGColor(red: 0.20, green: 0.44, blue: 0.96, alpha: 0.08),
            CGColor(red: 0.10, green: 0.20, blue: 0.50, alpha: 0.0)
        ] as CFArray,
        locations: [0.0, 0.45, 1.0]
    )!
    ctx.drawRadialGradient(
        ambientGlow,
        startCenter: CGPoint(x: s * 0.58, y: s * 0.60),
        startRadius: 0,
        endCenter: CGPoint(x: s * 0.58, y: s * 0.60),
        endRadius: s * 0.48,
        options: []
    )

    // 3. Back Glass Pane (Origin Android Screen — sleek smartphone proportion, shifted down-left)
    let backW = s * 0.318
    let backH = s * 0.542
    let backRect = CGRect(
        x: s * 0.422 - backW / 2,
        y: s * 0.448 - backH / 2,
        width: backW,
        height: backH
    )
    let backRadius = backW * 0.215
    let backPath = CGPath(roundedRect: backRect, cornerWidth: backRadius, cornerHeight: backRadius, transform: nil)

    // Subtle elevation under back pane
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.016),
        blur: s * 0.04,
        color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.55)
    )
    ctx.addPath(backPath)
    ctx.setFillColor(CGColor(red: 0.10, green: 0.14, blue: 0.24, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // Frosted slate-cobalt fill for back pane
    ctx.saveGState()
    ctx.addPath(backPath)
    ctx.clip()
    let backGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            CGColor(red: 0.20, green: 0.28, blue: 0.44, alpha: 0.92),
            CGColor(red: 0.10, green: 0.14, blue: 0.25, alpha: 0.96),
            CGColor(red: 0.065, green: 0.09, blue: 0.16, alpha: 1.0)
        ] as CFArray,
        locations: [0.0, 0.52, 1.0]
    )!
    ctx.drawLinearGradient(
        backGrad,
        start: CGPoint(x: backRect.minX, y: backRect.maxY),
        end: CGPoint(x: backRect.maxX, y: backRect.minY),
        options: []
    )
    ctx.restoreGState()

    // Back pane crisp razor-thin rim
    ctx.saveGState()
    ctx.addPath(backPath)
    ctx.setStrokeColor(CGColor(red: 0.56, green: 0.78, blue: 1.0, alpha: 0.30))
    ctx.setLineWidth(max(1.0, s * 0.0085))
    ctx.strokePath()
    ctx.restoreGState()

    // 4. Concentrated Luminous Projection Glow between the two panes
    let bridgeGlow = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            CGColor(red: 0.40, green: 0.86, blue: 1.0, alpha: 0.40),
            CGColor(red: 0.20, green: 0.52, blue: 1.0, alpha: 0.0)
        ] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawRadialGradient(
        bridgeGlow,
        startCenter: CGPoint(x: s * 0.51, y: s * 0.51),
        startRadius: 0,
        endCenter: CGPoint(x: s * 0.51, y: s * 0.51),
        endRadius: s * 0.26,
        options: []
    )

    // 5. Front Glass Pane (Mirrored Floating Screen — sleek smartphone proportion, shifted up-right)
    let frontW = s * 0.326
    let frontH = s * 0.554
    let frontRect = CGRect(
        x: s * 0.576 - frontW / 2,
        y: s * 0.548 - frontH / 2,
        width: frontW,
        height: frontH
    )
    let frontRadius = frontW * 0.215
    let frontPath = CGPath(roundedRect: frontRect, cornerWidth: frontRadius, cornerHeight: frontRadius, transform: nil)

    // Deep sculpted shadow cast by the elevated front pane onto the back pane
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: -s * 0.022, height: -s * 0.028),
        blur: s * 0.058,
        color: CGColor(red: 0.01, green: 0.02, blue: 0.05, alpha: 0.72)
    )
    ctx.addPath(frontPath)
    ctx.setFillColor(CGColor(red: 0.14, green: 0.42, blue: 0.92, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // Luminous Liquid-Glass Gradient inside the Front Pane
    ctx.saveGState()
    ctx.addPath(frontPath)
    ctx.clip()

    let frontGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            CGColor(red: 0.48, green: 0.87, blue: 1.0, alpha: 1.0),   // Crisp Ice-Cyan top-left
            CGColor(red: 0.17, green: 0.50, blue: 0.98, alpha: 1.0),  // Electric Sapphire mid
            CGColor(red: 0.14, green: 0.28, blue: 0.76, alpha: 1.0),  // Deep Cobalt
            CGColor(red: 0.07, green: 0.11, blue: 0.30, alpha: 1.0)   // Midnight Indigo base
        ] as CFArray,
        locations: [0.0, 0.36, 0.72, 1.0]
    )!
    ctx.drawLinearGradient(
        frontGrad,
        start: CGPoint(x: frontRect.minX, y: frontRect.maxY),
        end: CGPoint(x: frontRect.maxX, y: frontRect.minY),
        options: []
    )

    // Soft internal radial bloom at upper-left corner (glass refraction)
    let innerBloom = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            CGColor(red: 0.86, green: 0.97, blue: 1.0, alpha: 0.52),
            CGColor(red: 0.55, green: 0.88, blue: 1.0, alpha: 0.0)
        ] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawRadialGradient(
        innerBloom,
        startCenter: CGPoint(x: frontRect.minX + frontW * 0.26, y: frontRect.maxY - frontH * 0.18),
        startRadius: 0,
        endCenter: CGPoint(x: frontRect.minX + frontW * 0.26, y: frontRect.maxY - frontH * 0.18),
        endRadius: frontW * 0.82,
        options: []
    )

    // Subtle crisp diagonal glass sheen band
    ctx.saveGState()
    let sheenPath = CGMutablePath()
    sheenPath.move(to: CGPoint(x: frontRect.minX - frontW * 0.1, y: frontRect.maxY + frontH * 0.05))
    sheenPath.addLine(to: CGPoint(x: frontRect.minX + frontW * 0.74, y: frontRect.maxY + frontH * 0.05))
    sheenPath.addLine(to: CGPoint(x: frontRect.minX - frontW * 0.1, y: frontRect.minY + frontH * 0.42))
    sheenPath.closeSubpath()
    ctx.addPath(sheenPath)
    ctx.clip()
    let sheenGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.14),
            CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.0)
        ] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawLinearGradient(
        sheenGrad,
        start: CGPoint(x: frontRect.minX, y: frontRect.maxY),
        end: CGPoint(x: frontRect.midX, y: frontRect.midY),
        options: []
    )
    ctx.restoreGState()

    // Minimal floating gesture indicator pill near bottom of front pane
    let pillW = frontW * 0.34
    let pillH = max(1.4, s * 0.014)
    let pillRect = CGRect(
        x: frontRect.midX - pillW / 2,
        y: frontRect.minY + frontH * 0.075,
        width: pillW,
        height: pillH
    )
    let pillPath = CGPath(roundedRect: pillRect, cornerWidth: pillH / 2, cornerHeight: pillH / 2, transform: nil)
    ctx.addPath(pillPath)
    ctx.setFillColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.76))
    ctx.fillPath()

    ctx.restoreGState() // End front pane clip

    // 6. Precision Razor-Thin Specular Rim Stroke on Front Pane
    ctx.saveGState()
    let rimWidth = max(1.0, s * 0.0095)
    let strokedFront = frontPath.copy(strokingWithWidth: rimWidth, lineCap: .round, lineJoin: .round, miterLimit: 4)
    ctx.addPath(strokedFront)
    ctx.clip()
    let rimGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.85),
            CGColor(red: 0.62, green: 0.90, blue: 1.0, alpha: 0.45),
            CGColor(red: 0.30, green: 0.56, blue: 1.0, alpha: 0.18)
        ] as CFArray,
        locations: [0.0, 0.45, 1.0]
    )!
    ctx.drawLinearGradient(
        rimGrad,
        start: CGPoint(x: frontRect.minX, y: frontRect.maxY),
        end: CGPoint(x: frontRect.maxX, y: frontRect.minY),
        options: []
    )
    ctx.restoreGState()

    // 7. Outer Squircle Subtle Studio Inner Bevel
    ctx.saveGState()
    let bevelWidth = max(1.0, s * 0.010)
    let strokedSquircle = squirclePath.copy(strokingWithWidth: bevelWidth, lineCap: .round, lineJoin: .round, miterLimit: 4)
    ctx.addPath(strokedSquircle)
    ctx.clip()
    let bevelGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.24),
            CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.05)
        ] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawLinearGradient(
        bevelGrad,
        start: CGPoint(x: s * 0.5, y: iconRect.maxY),
        end: CGPoint(x: s * 0.5, y: iconRect.minY),
        options: []
    )
    ctx.restoreGState()

    ctx.restoreGState() // End squircle clip

    let cgImage = ctx.makeImage()!
    let rep = NSBitmapImageRep(cgImage: cgImage)
    return rep.representation(using: .png, properties: [:])!
}

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (filename, px) in specs {
    let png = renderIcon(size: px)
    try png.write(to: outDir.appendingPathComponent(filename))
}
print("Generated Glance iconset at \(outDir.path)")
