#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

func renderIcon(size: Int) -> NSImage {
    let s = CGFloat(size)
    let image = NSImage(size: NSSize(width: s, height: s))
    image.lockFocus()

    guard let ctx = NSGraphicsContext.current?.cgContext else {
        image.unlockFocus()
        return image
    }

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high

    // Standard macOS icon squircle inset (~10% margin, ~22.5% corner radius of tile)
    let inset = s * 0.098
    let tileRect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let cornerRadius = tileRect.width * 0.225
    let tilePath = CGPath(
        roundedRect: tileRect,
        cornerWidth: cornerRadius,
        cornerHeight: cornerRadius,
        transform: nil
    )

    // Subtle drop shadow
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.018),
        blur: s * 0.035,
        color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.45)
    )
    ctx.addPath(tilePath)
    ctx.setFillColor(CGColor(red: 0.08, green: 0.05, blue: 0.05, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // Clip to rounded tile
    ctx.saveGState()
    ctx.addPath(tilePath)
    ctx.clip()

    // Deep obsidian-charcoal background gradient
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bgColors = [
        CGColor(red: 0.16, green: 0.09, blue: 0.08, alpha: 1.0),
        CGColor(red: 0.06, green: 0.03, blue: 0.03, alpha: 1.0)
    ] as CFArray
    if let bgGradient = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            bgGradient,
            start: CGPoint(x: s / 2, y: tileRect.maxY),
            end: CGPoint(x: s / 2, y: tileRect.minY),
            options: []
        )
    }

    // Soft radial ember glow behind the flame
    let glowColors = [
        CGColor(red: 1.0, green: 0.28, blue: 0.06, alpha: 0.42),
        CGColor(red: 0.85, green: 0.12, blue: 0.04, alpha: 0.14),
        CGColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 0.0)
    ] as CFArray
    if let glowGradient = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 0.5, 1.0]) {
        let glowCenter = CGPoint(x: s * 0.5, y: s * 0.45)
        ctx.drawRadialGradient(
            glowGradient,
            startCenter: glowCenter,
            startRadius: 0,
            endCenter: glowCenter,
            endRadius: tileRect.width * 0.48,
            options: []
        )
    }

    // Render SF Symbol "flame.fill" into an offscreen mask, then fill with amber->crimson gradient
    let symbolConfig = NSImage.SymbolConfiguration(pointSize: tileRect.width * 0.54, weight: .regular)
    if let symbol = NSImage(systemSymbolName: "flame.fill", accessibilityDescription: nil)?
        .withSymbolConfiguration(symbolConfig) {

        let symSize = symbol.size
        let drawWidth = symSize.width
        let drawHeight = symSize.height
        let drawRect = CGRect(
            x: (s - drawWidth) / 2.0,
            y: (s - drawHeight) / 2.0 - s * 0.01,
            width: drawWidth,
            height: drawHeight
        )

        var proposedRect = CGRect(origin: .zero, size: symSize)
        if let cgMask = symbol.cgImage(forProposedRect: &proposedRect, context: nil, hints: nil) {
            ctx.saveGState()
            ctx.clip(to: drawRect, mask: cgMask)

            let flameColors = [
                CGColor(red: 1.00, green: 0.83, blue: 0.36, alpha: 1.0), // Warm gold tip
                CGColor(red: 1.00, green: 0.48, blue: 0.10, alpha: 1.0), // Rich amber
                CGColor(red: 0.84, green: 0.13, blue: 0.09, alpha: 1.0)  // Deep ember red
            ] as CFArray
            if let flameGradient = CGGradient(colorsSpace: colorSpace, colors: flameColors, locations: [0.0, 0.48, 1.0]) {
                ctx.drawLinearGradient(
                    flameGradient,
                    start: CGPoint(x: s / 2, y: drawRect.maxY),
                    end: CGPoint(x: s / 2, y: drawRect.minY),
                    options: []
                )
            }
            ctx.restoreGState()
        }
    }

    // Crisp subtle inner highlight border
    ctx.addPath(tilePath)
    ctx.setStrokeColor(CGColor(red: 1.0, green: 0.55, blue: 0.35, alpha: 0.18))
    ctx.setLineWidth(max(1.0, s * 0.004))
    ctx.strokePath()

    ctx.restoreGState()
    image.unlockFocus()
    return image
}

func pngData(_ image: NSImage, pixelSize: Int) throws -> Data {
    guard let rep = NSBitmapImageRep(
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
    ) else {
        throw NSError(domain: "IconGen", code: 1)
    }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: NSRect(x: 0, y: 0, width: pixelSize, height: pixelSize))
    NSGraphicsContext.restoreGraphicsState()

    guard let data = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "IconGen", code: 2)
    }
    return data
}

func appendUInt32BE(_ value: UInt32, to data: inout Data) {
    var be = value.bigEndian
    withUnsafeBytes(of: &be) { data.append(contentsOf: $0) }
}

func writeICNS(from image: NSImage, to url: URL) throws {
    // Use Apple's modern PNG-only .icns chunk types (ic07–ic14).
    // Legacy icp4/icp5/icp6 chunks can be mis-decoded as raw ARGB by Finder's
    // small-icon renderer on modern macOS.
    let entries: [(ostype: String, pixels: Int)] = [
        ("ic11", 32),   // 16x16@2x
        ("ic12", 64),   // 32x32@2x
        ("ic07", 128),  // 128x128
        ("ic13", 256),  // 128x128@2x
        ("ic08", 256),  // 256x256
        ("ic14", 512),  // 256x256@2x
        ("ic09", 512),  // 512x512
        ("ic10", 1024)  // 512x512@2x
    ]

    var body = Data()
    for entry in entries {
        let png = try pngData(image, pixelSize: entry.pixels)
        body.append(contentsOf: entry.ostype.utf8)
        appendUInt32BE(UInt32(8 + png.count), to: &body)
        body.append(png)
    }

    var fileData = Data()
    fileData.append(contentsOf: "icns".utf8)
    appendUInt32BE(UInt32(8 + body.count), to: &fileData)
    fileData.append(body)

    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try fileData.write(to: url)
}

let outputPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Resources/AppIcon.icns"
let outputURL = URL(fileURLWithPath: outputPath)
let master = renderIcon(size: 1024)
try writeICNS(from: master, to: outputURL)
print("Generated \(outputURL.path)")
