#!/usr/bin/env swift
import AppKit
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: make_icon.swift <output.icns> [output_preview.png]\n", stderr)
    exit(1)
}

let outputPath = CommandLine.arguments[1]
let previewPath = CommandLine.arguments.count >= 3 ? CommandLine.arguments[2] : nil
let fm = FileManager.default
let tmpDir = fm.temporaryDirectory.appendingPathComponent("LogidIcon-\(UUID().uuidString).iconset")

try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)
defer { try? fm.removeItem(at: tmpDir) }

func renderIcon(pixels: Int) -> Data? {
    let size = NSSize(width: pixels, height: pixels)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixels,
        pixelsHigh: pixels,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }
    rep.size = size

    NSGraphicsContext.saveGraphicsState()
    guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.current = ctx
    ctx.shouldAntialias = true

    let s = CGFloat(pixels) / 1024.0
    let charcoal = NSColor(srgbRed: 0.110, green: 0.106, blue: 0.098, alpha: 1.0)    // #1C1B19
    let alabaster = NSColor(srgbRed: 0.961, green: 0.941, blue: 0.902, alpha: 1.0)   // #F5F0E6
    let terracotta = NSColor(srgbRed: 0.851, green: 0.467, blue: 0.341, alpha: 1.0)  // #D97757

    // Outer macOS squircle with subtle drop shadow
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor(white: 0, alpha: 0.26)
    shadow.shadowOffset = NSSize(width: 0, height: -12 * s)
    shadow.shadowBlurRadius = 22 * s
    shadow.set()

    let bgRect = NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
    let bgPath = NSBezierPath(roundedRect: bgRect, xRadius: 186 * s, yRadius: 186 * s)
    charcoal.setFill()
    bgPath.fill()
    NSGraphicsContext.restoreGraphicsState()

    // Centered minimalist mouse pill silhouette (AppKit y=0 at bottom)
    let mouseW: CGFloat = 332 * s
    let mouseH: CGFloat = 532 * s
    let mouseRect = NSRect(
        x: (1024 * s - mouseW) / 2,
        y: (1024 * s - mouseH) / 2,
        width: mouseW,
        height: mouseH
    )
    alabaster.setFill()
    NSBezierPath(roundedRect: mouseRect, xRadius: mouseW / 2, yRadius: mouseW / 2).fill()

    // Top button split seam (connects top of mouse pill into scroll slot)
    let seamW: CGFloat = 22 * s
    let slotW: CGFloat = 68 * s
    let slotH: CGFloat = 172 * s
    let slotY: CGFloat = 532 * s
    let seamTop: CGFloat = mouseRect.maxY + 2 * s
    let seamRect = NSRect(
        x: (1024 * s - seamW) / 2,
        y: slotY + slotH - 12 * s,
        width: seamW,
        height: seamTop - (slotY + slotH - 12 * s)
    )
    charcoal.setFill()
    NSBezierPath(rect: seamRect).fill()

    // Scroll-wheel cutout pill
    let slotRect = NSRect(
        x: (1024 * s - slotW) / 2,
        y: slotY,
        width: slotW,
        height: slotH
    )
    charcoal.setFill()
    NSBezierPath(roundedRect: slotRect, xRadius: slotW / 2, yRadius: slotW / 2).fill()

    // Terracotta accent dot inside scroll slot
    let dotD: CGFloat = 40 * s
    let dotRect = NSRect(
        x: (1024 * s - dotD) / 2,
        y: slotY + slotH * 0.50 - dotD / 2,
        width: dotD,
        height: dotD
    )
    terracotta.setFill()
    NSBezierPath(ovalIn: dotRect).fill()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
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
    ("icon_512x512@2x.png", 1024),
]

for (name, px) in specs {
    guard let png = renderIcon(pixels: px) else {
        fputs("Failed to render \(name)\n", stderr)
        exit(1)
    }
    try png.write(to: tmpDir.appendingPathComponent(name))
    if px == 1024, let p = previewPath {
        try png.write(to: URL(fileURLWithPath: p))
    }
}

let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", tmpDir.path, "-o", outputPath]
try proc.run()
proc.waitUntilExit()
exit(proc.terminationStatus)
