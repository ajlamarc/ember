#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// MARK: - Color Temperature Math (mirrors EmberCore)

struct RGB {
    let r: CGFloat
    let g: CGFloat
    let b: CGFloat
}

func rgbFor(kelvin: Double, pureRedMix: Double) -> RGB {
    let clamped = min(max(kelvin, 1000.0), 6500.0)
    let temp = clamped / 100.0
    let refG = 99.4708025861 * log(65.0) - 161.1195681661
    let refB = 138.5177312231 * log(55.0) - 305.0447927307

    let gBase = min(max((99.4708025861 * log(temp) - 161.1195681661) / refG, 0.0), 1.0)
    let bBase: Double = temp <= 19.0 ? 0.0 : min(max((138.5177312231 * log(temp - 10.0) - 305.0447927307) / refB, 0.0), 1.0)

    let g = gBase * (1.0 - pureRedMix)
    let b = bBase * (1.0 - pureRedMix)
    return RGB(r: 1.0, g: CGFloat(g), b: CGFloat(b))
}

// MARK: - Export 256x256 App Icon PNG

func exportLogoPNG(fromICNS icnsPath: String, to pngPath: String) throws {
    guard let img = NSImage(contentsOfFile: icnsPath) else {
        throw NSError(domain: "Assets", code: 1, userInfo: [NSLocalizedDescriptionKey: "Missing \(icnsPath)"])
    }
    let size = 256
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { throw NSError(domain: "Assets", code: 2) }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.imageInterpolation = .high
    img.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
    NSGraphicsContext.restoreGraphicsState()

    guard let data = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "Assets", code: 3)
    }
    try data.write(to: URL(fileURLWithPath: pngPath))
}

// MARK: - Animated Demo GIF Renderer

struct Stage {
    let id: Int
    let name: String
    let badge: String
    let kelvin: Double
    let pureRed: Bool
    let brightness: Double
    let timeLabel: String
}

let stages: [Stage] = [
    Stage(id: 0, name: "Day", badge: "3400K", kelvin: 3400, pureRed: false, brightness: 1.00, timeLabel: "1:30 PM • Solar Day"),
    Stage(id: 1, name: "Evening", badge: "1900K", kelvin: 1900, pureRed: false, brightness: 0.85, timeLabel: "4:15 PM • Golden Hour"),
    Stage(id: 2, name: "Night", badge: "1200K", kelvin: 1200, pureRed: false, brightness: 0.65, timeLabel: "6:15 PM • After Dark"),
    Stage(id: 3, name: "Pure Red", badge: "G=0, B=0", kelvin: 1000, pureRed: true, brightness: 0.50, timeLabel: "9:30 PM • Pre-Sleep")
]

func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double {
    a + (b - a) * t
}

func easeInOut(_ t: Double) -> Double {
    t < 0.5 ? 2 * t * t : 1 - pow(-2 * t + 2, 2) / 2
}

func tinted(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1.0, filter: RGB, dim: CGFloat) -> NSColor {
    // Keep visual brightness readable in the GIF (scale gently so Pure Red stays punchy)
    let visualDim = 0.55 + 0.45 * dim
    return NSColor(
        red: min(r * filter.r * visualDim, 1.0),
        green: min(g * filter.g * visualDim, 1.0),
        blue: min(b * filter.b * visualDim, 1.0),
        alpha: a
    )
}

func drawText(_ string: String, at point: CGPoint, font: NSFont, color: NSColor, alignment: NSTextAlignment = .left, maxWidth: CGFloat? = nil) {
    let style = NSMutableParagraphStyle()
    style.alignment = alignment
    let attrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: color,
        .paragraphStyle: style
    ]
    let attrStr = NSAttributedString(string: string, attributes: attrs)
    if let w = maxWidth {
        let h = attrStr.size().height
        attrStr.draw(in: NSRect(x: point.x, y: point.y, width: w, height: h))
    } else {
        attrStr.draw(at: point)
    }
}

func drawRoundedRect(_ ctx: CGContext, rect: CGRect, radius: CGFloat, fill: NSColor? = nil, stroke: NSColor? = nil, lineWidth: CGFloat = 1.0) {
    let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    if let fill {
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setFillColor(fill.cgColor)
        ctx.fillPath()
        ctx.restoreGState()
    }
    if let stroke {
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setStrokeColor(stroke.cgColor)
        ctx.setLineWidth(lineWidth)
        ctx.strokePath()
        ctx.restoreGState()
    }
}

func renderFrame(
    kelvin: Double,
    pureRedMix: Double,
    brightness: Double,
    activeStageIndex: Int,
    timeLabel: String
) -> CGImage {
    let width = 800
    let height = 450
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: width,
        pixelsHigh: height,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!

    NSGraphicsContext.saveGraphicsState()
    let nsCtx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = nsCtx
    let ctx = nsCtx.cgContext
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    let filter = rgbFor(kelvin: kelvin, pureRedMix: pureRedMix)
    let dim = CGFloat(brightness)
    let isPureRed = pureRedMix > 0.5
    let accent = isPureRed
        ? NSColor(red: 0.95, green: 0.24, blue: 0.18, alpha: 1.0)
        : NSColor(red: 1.0, green: 0.54, blue: 0.14, alpha: 1.0)

    // 1. Outer dark canvas background (tinted subtly by the active circadian phase)
    let bgColor = tinted(0.11, 0.12, 0.16, filter: filter, dim: dim)
    ctx.setFillColor(bgColor.cgColor)
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

    // Subtle warm ambient glow behind the desktop
    let cs = CGColorSpaceCreateDeviceRGB()
    let glowColor = tinted(0.32, 0.20, 0.14, 0.55, filter: filter, dim: dim).cgColor
    let clearColor = CGColor(red: 0, green: 0, blue: 0, alpha: 0)
    if let grad = CGGradient(colorsSpace: cs, colors: [glowColor, clearColor] as CFArray, locations: [0, 1]) {
        ctx.drawRadialGradient(
            grad,
            startCenter: CGPoint(x: 250, y: 240),
            startRadius: 10,
            endCenter: CGPoint(x: 250, y: 240),
            endRadius: 340,
            options: []
        )
    }

    // 2. macOS Top Menu Bar
    let menuBarRect = CGRect(x: 0, y: height - 28, width: width, height: 28)
    ctx.setFillColor(tinted(0.15, 0.16, 0.20, 0.92, filter: filter, dim: dim).cgColor)
    ctx.fill(menuBarRect)
    ctx.setFillColor(tinted(1, 1, 1, 0.08, filter: filter, dim: dim).cgColor)
    ctx.fill(CGRect(x: 0, y: height - 29, width: width, height: 1))

    drawText("Finder   File   Edit   View", at: CGPoint(x: 16, y: CGFloat(height) - 21), font: .systemFont(ofSize: 11, weight: .medium), color: tinted(0.92, 0.93, 0.96, 0.85, filter: filter, dim: dim))
    drawText(timeLabel, at: CGPoint(x: 520, y: CGFloat(height) - 21), font: .systemFont(ofSize: 11, weight: .medium), color: tinted(0.95, 0.95, 0.98, 0.9, filter: filter, dim: dim), alignment: .right, maxWidth: 230)

    // Menu bar flame icon
    if let flame = NSImage(systemSymbolName: "flame.fill", accessibilityDescription: nil)?
        .withSymbolConfiguration(.init(pointSize: 12, weight: .semibold)) {
        let tintedFlame = flame.copy() as! NSImage
        tintedFlame.lockFocus()
        accent.set()
        NSRect(origin: .zero, size: tintedFlame.size).fill(using: .sourceAtop)
        tintedFlame.unlockFocus()
        tintedFlame.draw(in: NSRect(x: 764, y: height - 22, width: 14, height: 16))
    }

    // 3. Left Side: Mockup App Window showing live filtered screen output
    let winRect = CGRect(x: 26, y: 122, width: 454, height: 274)
    drawRoundedRect(ctx, rect: winRect, radius: 12, fill: tinted(0.14, 0.15, 0.19, 0.96, filter: filter, dim: dim), stroke: tinted(1, 1, 1, 0.12, filter: filter, dim: dim))

    // Window title bar & traffic lights
    let tbRect = CGRect(x: winRect.minX, y: winRect.maxY - 30, width: winRect.width, height: 30)
    drawRoundedRect(ctx, rect: tbRect, radius: 12, fill: tinted(0.18, 0.19, 0.24, 0.95, filter: filter, dim: dim))
    ctx.setFillColor(tinted(0.18, 0.19, 0.24, 0.95, filter: filter, dim: dim).cgColor)
    ctx.fill(CGRect(x: winRect.minX, y: winRect.maxY - 30, width: winRect.width, height: 14))

    let dots: [(CGFloat, CGFloat, CGFloat)] = [(0.98, 0.37, 0.34), (0.98, 0.74, 0.20), (0.18, 0.78, 0.35)]
    for (idx, d) in dots.enumerated() {
        ctx.setFillColor(tinted(d.0, d.1, d.2, filter: filter, dim: dim).cgColor)
        ctx.fillEllipse(in: CGRect(x: winRect.minX + 14 + CGFloat(idx) * 18, y: winRect.maxY - 20, width: 10, height: 10))
    }
    drawText("Display Preview — Live Circadian Filter", at: CGPoint(x: winRect.minX + 76, y: winRect.maxY - 22), font: .systemFont(ofSize: 11, weight: .medium), color: tinted(0.82, 0.85, 0.90, 0.8, filter: filter, dim: dim))

    // Simulated bright white + colorful UI content inside the window (so you really see the Kelvin & Pure Red transformation!)
    let card1 = CGRect(x: winRect.minX + 18, y: winRect.maxY - 118, width: 418, height: 72)
    drawRoundedRect(ctx, rect: card1, radius: 8, fill: tinted(0.95, 0.96, 0.98, 1.0, filter: filter, dim: dim))
    drawText("Circadian Display Output", at: CGPoint(x: card1.minX + 14, y: card1.maxY - 28), font: .systemFont(ofSize: 14, weight: .bold), color: tinted(0.12, 0.14, 0.18, filter: filter, dim: dim))
    drawText("White surfaces and blue UI accents warm smoothly as the sun sets.", at: CGPoint(x: card1.minX + 14, y: card1.maxY - 50), font: .systemFont(ofSize: 11, weight: .regular), color: tinted(0.32, 0.36, 0.44, filter: filter, dim: dim))

    // Code / syntax lines showing blue, green, cyan, white channels reacting to the filter
    let codeLines: [(String, CGFloat, CGFloat, CGFloat)] = [
        ("let schedule = CircadianSchedule.preset(for: .now)", 0.45, 0.78, 1.00),
        ("let lut = ColorTemperature.gammaTables(kelvin: \(Int(kelvin.rounded())))", 0.55, 0.92, 0.65),
        ("CGSetDisplayTransferByTable(displayID, 256, &r, &g, &b)", 0.95, 0.95, 0.98),
        ("// Zero-PWM dimming • Blue: \(Int((filter.b * 100).rounded()))% • Green: \(Int((filter.g * 100).rounded()))%", 0.70, 0.75, 0.85)
    ]
    for (idx, line) in codeLines.enumerated() {
        let y = winRect.maxY - 150 - CGFloat(idx) * 24
        drawText(line.0, at: CGPoint(x: winRect.minX + 20, y: y), font: .monospacedSystemFont(ofSize: 11, weight: .medium), color: tinted(line.1, line.2, line.3, filter: filter, dim: dim))
    }

    // 4. Bottom-Left Card: Live RGB Spectrum Output Meter (unfiltered HUD so user can read exact R/G/B %!)
    let meterRect = CGRect(x: 26, y: 24, width: 454, height: 82)
    drawRoundedRect(ctx, rect: meterRect, radius: 12, fill: NSColor(red: 0.10, green: 0.10, blue: 0.12, alpha: 0.92), stroke: NSColor(white: 1.0, alpha: 0.12))
    drawText("SPECTRUM OUTPUT", at: CGPoint(x: meterRect.minX + 16, y: meterRect.maxY - 22), font: .systemFont(ofSize: 10, weight: .bold), color: NSColor(white: 0.65, alpha: 1.0))
    let modeText = isPureRed ? "Pure Red (G=0, B=0)" : "\(Int(kelvin.rounded()))K"
    drawText("\(modeText)  •  \(Int((brightness * 100).rounded()))% Zero-PWM", at: CGPoint(x: meterRect.minX + 170, y: meterRect.maxY - 22), font: .monospacedSystemFont(ofSize: 10, weight: .semibold), color: accent, alignment: .right, maxWidth: 268)

    let channels: [(String, CGFloat, NSColor)] = [
        ("RED", filter.r * dim, NSColor(red: 0.95, green: 0.25, blue: 0.20, alpha: 1.0)),
        ("GRN", filter.g * dim, NSColor(red: 0.24, green: 0.80, blue: 0.42, alpha: 1.0)),
        ("BLU", filter.b * dim, NSColor(red: 0.24, green: 0.56, blue: 0.98, alpha: 1.0))
    ]
    for (idx, ch) in channels.enumerated() {
        let barX = meterRect.minX + 16 + CGFloat(idx) * 145
        let barY = meterRect.minY + 18
        let barW: CGFloat = 128
        drawText("\(ch.0) \(Int((ch.1 * 100).rounded()))%", at: CGPoint(x: barX, y: barY + 14), font: .monospacedSystemFont(ofSize: 10, weight: .semibold), color: NSColor(white: 0.85, alpha: 1.0))
        drawRoundedRect(ctx, rect: CGRect(x: barX, y: barY, width: barW, height: 8), radius: 4, fill: NSColor(white: 1.0, alpha: 0.10))
        let fillW = max(ch.1 > 0.005 ? 6 : 0, barW * ch.1)
        if fillW > 0 {
            drawRoundedRect(ctx, rect: CGRect(x: barX, y: barY, width: fillW, height: 8), radius: 4, fill: ch.2)
        }
    }

    // 5. Right Side: Faithful Ember macOS Popover
    let popRect = CGRect(x: 500, y: 24, width: 274, height: 386)
    drawRoundedRect(ctx, rect: popRect, radius: 14, fill: NSColor(red: 0.12, green: 0.12, blue: 0.14, alpha: 0.97), stroke: NSColor(white: 1.0, alpha: 0.14))

    // Popover Header
    if let flame = NSImage(systemSymbolName: "flame.fill", accessibilityDescription: nil)?
        .withSymbolConfiguration(.init(pointSize: 18, weight: .semibold)) {
        let tintedFlame = flame.copy() as! NSImage
        tintedFlame.lockFocus()
        accent.set()
        NSRect(origin: .zero, size: tintedFlame.size).fill(using: .sourceAtop)
        tintedFlame.unlockFocus()
        tintedFlame.draw(in: NSRect(x: popRect.minX + 16, y: popRect.maxY - 40, width: 18, height: 22))
    }
    drawText("Ember", at: CGPoint(x: popRect.minX + 42, y: popRect.maxY - 32), font: .systemFont(ofSize: 14, weight: .bold), color: .white)
    drawText("\(isPureRed ? "Pure Red" : "\(Int(kelvin.rounded()))K") • \(Int((brightness * 100).rounded()))% brightness", at: CGPoint(x: popRect.minX + 42, y: popRect.maxY - 47), font: .systemFont(ofSize: 10, weight: .regular), color: NSColor(white: 0.62, alpha: 1.0))

    // Master switch (ON)
    let swRect = CGRect(x: popRect.maxX - 46, y: popRect.maxY - 36, width: 30, height: 17)
    drawRoundedRect(ctx, rect: swRect, radius: 8.5, fill: accent)
    ctx.setFillColor(NSColor.white.cgColor)
    ctx.fillEllipse(in: CGRect(x: swRect.maxX - 15, y: swRect.minY + 2, width: 13, height: 13))

    // Divider
    ctx.setFillColor(NSColor(white: 1.0, alpha: 0.08).cgColor)
    ctx.fill(CGRect(x: popRect.minX + 16, y: popRect.maxY - 58, width: popRect.width - 32, height: 1))

    // Presets 2x2 Grid
    drawText("Presets", at: CGPoint(x: popRect.minX + 16, y: popRect.maxY - 76), font: .systemFont(ofSize: 10, weight: .medium), color: NSColor(white: 0.6, alpha: 1.0))

    let presetMeta: [(String, String)] = [("Day", "3400K"), ("Evening", "1900K"), ("Night", "1200K"), ("Pure Red", "Red only")]
    for i in 0..<4 {
        let col = i % 2
        let row = i / 2
        let btnW: CGFloat = 117
        let btnH: CGFloat = 40
        let bx = popRect.minX + 16 + CGFloat(col) * (btnW + 8)
        let by = popRect.maxY - 122 - CGFloat(row) * (btnH + 8)
        let selected = (i == activeStageIndex)
        let pTint = i == 3 ? NSColor(red: 0.95, green: 0.24, blue: 0.18, alpha: 1.0) : NSColor(red: 1.0, green: 0.54, blue: 0.14, alpha: 1.0)
        drawRoundedRect(
            ctx,
            rect: CGRect(x: bx, y: by, width: btnW, height: btnH),
            radius: 8,
            fill: selected ? pTint.withAlphaComponent(0.22) : NSColor(white: 1.0, alpha: 0.05),
            stroke: selected ? pTint.withAlphaComponent(0.75) : NSColor.clear,
            lineWidth: 1.2
        )
        drawText(presetMeta[i].0, at: CGPoint(x: bx + 10, y: by + 20), font: .systemFont(ofSize: 11.5, weight: .semibold), color: .white)
        drawText(presetMeta[i].1, at: CGPoint(x: bx + 10, y: by + 6), font: .systemFont(ofSize: 9.5, weight: .regular), color: NSColor(white: 0.65, alpha: 1.0))
    }

    // Solar Schedule box
    let solRect = CGRect(x: popRect.minX + 16, y: popRect.maxY - 232, width: popRect.width - 32, height: 50)
    drawRoundedRect(ctx, rect: solRect, radius: 8, fill: NSColor(white: 1.0, alpha: 0.05))
    drawText("Solar Schedule", at: CGPoint(x: solRect.minX + 10, y: solRect.maxY - 20), font: .systemFont(ofSize: 11, weight: .semibold), color: .white)
    drawText("Sunrise 7:08 AM  •  Sunset 4:29 PM", at: CGPoint(x: solRect.minX + 10, y: solRect.minY + 10), font: .systemFont(ofSize: 9.5, weight: .regular), color: NSColor(white: 0.65, alpha: 1.0))
    let solSw = CGRect(x: solRect.maxX - 38, y: solRect.maxY - 22, width: 28, height: 15)
    drawRoundedRect(ctx, rect: solSw, radius: 7.5, fill: NSColor(red: 0.22, green: 0.78, blue: 0.35, alpha: 1.0))
    ctx.setFillColor(NSColor.white.cgColor)
    ctx.fillEllipse(in: CGRect(x: solSw.maxX - 13, y: solSw.minY + 2, width: 11, height: 11))

    // Sliders
    let sliderW = popRect.width - 32
    // Kelvin slider
    let kY = popRect.maxY - 278
    drawText("Color Temperature", at: CGPoint(x: popRect.minX + 16, y: kY + 14), font: .systemFont(ofSize: 10, weight: .medium), color: NSColor(white: 0.62, alpha: 1.0))
    drawText(isPureRed ? "Pure Red" : "\(Int(kelvin.rounded()))K", at: CGPoint(x: popRect.minX + 130, y: kY + 14), font: .monospacedSystemFont(ofSize: 10, weight: .semibold), color: isPureRed ? accent : .white, alignment: .right, maxWidth: 128)
    let kRatio = CGFloat((kelvin - 1000.0) / (6500.0 - 1000.0))
    drawRoundedRect(ctx, rect: CGRect(x: popRect.minX + 16, y: kY, width: sliderW, height: 5), radius: 2.5, fill: NSColor(white: 1.0, alpha: 0.14))
    drawRoundedRect(ctx, rect: CGRect(x: popRect.minX + 16, y: kY, width: max(6, sliderW * kRatio), height: 5), radius: 2.5, fill: NSColor(red: 1.0, green: 0.54, blue: 0.14, alpha: isPureRed ? 0.35 : 1.0))
    ctx.setFillColor(NSColor(white: 1.0, alpha: isPureRed ? 0.45 : 1.0).cgColor)
    ctx.fillEllipse(in: CGRect(x: popRect.minX + 16 + sliderW * kRatio - 6, y: kY - 4, width: 13, height: 13))

    // Pure Red toggle row
    let prY = popRect.maxY - 314
    drawText("Pure Red Mode", at: CGPoint(x: popRect.minX + 16, y: prY + 2), font: .systemFont(ofSize: 11.5, weight: .medium), color: isPureRed ? accent : .white)
    let prSw = CGRect(x: popRect.maxX - 44, y: prY, width: 28, height: 15)
    drawRoundedRect(ctx, rect: prSw, radius: 7.5, fill: isPureRed ? accent : NSColor(white: 1.0, alpha: 0.18))
    ctx.setFillColor(NSColor.white.cgColor)
    ctx.fillEllipse(in: CGRect(x: isPureRed ? prSw.maxX - 13 : prSw.minX + 2, y: prSw.minY + 2, width: 11, height: 11))

    // Brightness slider
    let bY = popRect.maxY - 356
    drawText("Zero-PWM Brightness", at: CGPoint(x: popRect.minX + 16, y: bY + 14), font: .systemFont(ofSize: 10, weight: .medium), color: NSColor(white: 0.62, alpha: 1.0))
    drawText("\(Int((brightness * 100).rounded()))%", at: CGPoint(x: popRect.minX + 130, y: bY + 14), font: .monospacedSystemFont(ofSize: 10, weight: .semibold), color: .white, alignment: .right, maxWidth: 128)
    let bRatio = CGFloat((brightness - 0.10) / 0.90)
    drawRoundedRect(ctx, rect: CGRect(x: popRect.minX + 16, y: bY, width: sliderW, height: 5), radius: 2.5, fill: NSColor(white: 1.0, alpha: 0.14))
    drawRoundedRect(ctx, rect: CGRect(x: popRect.minX + 16, y: bY, width: max(6, sliderW * bRatio), height: 5), radius: 2.5, fill: accent)
    ctx.setFillColor(NSColor.white.cgColor)
    ctx.fillEllipse(in: CGRect(x: popRect.minX + 16 + sliderW * bRatio - 6, y: bY - 4, width: 13, height: 13))

    NSGraphicsContext.restoreGraphicsState()
    return rep.cgImage!
}

func generateDemoGIF(to path: String, previewPNGPath: String? = nil) throws {
    var frames: [(image: CGImage, delay: Double)] = []

    for i in 0..<stages.count {
        let current = stages[i]
        let next = stages[(i + 1) % stages.count]

        // Hold on each preset so viewers can read the state cleanly
        let holdFrame = renderFrame(
            kelvin: current.kelvin,
            pureRedMix: current.pureRed ? 1.0 : 0.0,
            brightness: current.brightness,
            activeStageIndex: current.id,
            timeLabel: current.timeLabel
        )
        frames.append((holdFrame, 1.35))

        // Save a preview PNG of the Evening/Night transition for quick visual verification
        if i == 1, let previewPNGPath {
            let pngRep = NSBitmapImageRep(cgImage: holdFrame)
            if let data = pngRep.representation(using: .png, properties: [:]) {
                try data.write(to: URL(fileURLWithPath: previewPNGPath))
            }
        }

        // Smooth transition frames to the next preset
        let steps = 8
        for s in 1..<steps {
            let t = easeInOut(Double(s) / Double(steps))
            let k = lerp(current.kelvin, next.kelvin, t)
            let pr = lerp(current.pureRed ? 1.0 : 0.0, next.pureRed ? 1.0 : 0.0, t)
            let br = lerp(current.brightness, next.brightness, t)
            let idx = t < 0.5 ? current.id : next.id
            let label = t < 0.5 ? current.timeLabel : next.timeLabel
            let img = renderFrame(kelvin: k, pureRedMix: pr, brightness: br, activeStageIndex: idx, timeLabel: label)
            frames.append((img, 0.07))
        }
    }

    let url = URL(fileURLWithPath: path)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)

    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, frames.count, nil) else {
        throw NSError(domain: "Assets", code: 10)
    }

    let gifProps: [CFString: Any] = [
        kCGImagePropertyGIFDictionary: [
            kCGImagePropertyGIFLoopCount: 0
        ]
    ]
    CGImageDestinationSetProperties(dest, gifProps as CFDictionary)

    for frame in frames {
        let frameProps: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFDelayTime: frame.delay
            ]
        ]
        CGImageDestinationAddImage(dest, frame.image, frameProps as CFDictionary)
    }

    guard CGImageDestinationFinalize(dest) else {
        throw NSError(domain: "Assets", code: 11)
    }
}

try FileManager.default.createDirectory(atPath: "assets", withIntermediateDirectories: true)
try exportLogoPNG(fromICNS: "Resources/AppIcon.icns", to: "assets/ember-icon.png")
try generateDemoGIF(to: "assets/ember-demo.gif", previewPNGPath: "/tmp/ember-demo-preview.png")
print("Generated assets/ember-icon.png and assets/ember-demo.gif")
