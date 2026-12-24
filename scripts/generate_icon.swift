import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate_icon.swift <output_png_1024>\n", stderr)
    exit(1)
}

let outputPath = CommandLine.arguments[1]
let size = 1024
let colorSpace = CGColorSpaceCreateDeviceRGB()

guard let ctx = CGContext(
    data: nil,
    width: size,
    height: size,
    bitsPerComponent: 8,
    bytesPerRow: 0,
    space: colorSpace,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else {
    exit(1)
}

let rect = CGRect(x: 64, y: 64, width: 896, height: 896)
let bgPath = CGPath(roundedRect: rect, cornerWidth: 210, cornerHeight: 210, transform: nil)
ctx.addPath(bgPath)
ctx.clip()

// Deep midnight background gradient
let bgColors = [
    CGColor(red: 0.04, green: 0.06, blue: 0.12, alpha: 1.0),
    CGColor(red: 0.09, green: 0.11, blue: 0.22, alpha: 1.0),
    CGColor(red: 0.03, green: 0.04, blue: 0.08, alpha: 1.0)
] as CFArray
if let grad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 0.5, 1.0]) {
    ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: size), end: CGPoint(x: size, y: 0), options: [])
}

// Soft aurora glow behind the Dynamic Island
let glowColors = [
    CGColor(red: 0.12, green: 0.82, blue: 1.0, alpha: 0.55),
    CGColor(red: 0.48, green: 0.35, blue: 1.0, alpha: 0.25),
    CGColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 0.0)
] as CFArray
if let glow = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 0.45, 1.0]) {
    ctx.drawRadialGradient(
        glow,
        startCenter: CGPoint(x: 512, y: 540),
        startRadius: 20,
        endCenter: CGPoint(x: 512, y: 540),
        endRadius: 380,
        options: []
    )
}

// Obsidian MacBook Dynamic Island pill
let pillRect = CGRect(x: 192, y: 416, width: 640, height: 210)
let pillPath = CGPath(roundedRect: pillRect, cornerWidth: 105, cornerHeight: 105, transform: nil)
ctx.setFillColor(CGColor(red: 0.01, green: 0.01, blue: 0.02, alpha: 1.0))
ctx.addPath(pillPath)
ctx.fillPath()

ctx.setStrokeColor(CGColor(red: 0.45, green: 0.85, blue: 1.0, alpha: 0.65))
ctx.setLineWidth(6)
ctx.addPath(pillPath)
ctx.strokePath()

// Subtle equalizer bars inside the island
let barHeights: [CGFloat] = [56, 98, 72, 114, 62]
let barColor = CGColor(red: 0.22, green: 0.88, blue: 1.0, alpha: 1.0)
ctx.setFillColor(barColor)
for (i, h) in barHeights.enumerated() {
    let bx = 580 + CGFloat(i) * 32
    let by = 521 - h / 2
    let bPath = CGPath(roundedRect: CGRect(x: bx, y: by, width: 16, height: h), cornerWidth: 8, cornerHeight: 8, transform: nil)
    ctx.addPath(bPath)
    ctx.fillPath()
}

// Glowing album dot on the left wing
let dotRect = CGRect(x: 262, y: 472, width: 98, height: 98)
let dotPath = CGPath(roundedRect: dotRect, cornerWidth: 26, cornerHeight: 26, transform: nil)
ctx.saveGState()
ctx.addPath(dotPath)
ctx.clip()
let dotColors = [
    CGColor(red: 0.62, green: 0.32, blue: 1.0, alpha: 1.0),
    CGColor(red: 0.12, green: 0.85, blue: 0.96, alpha: 1.0)
] as CFArray
if let dGrad = CGGradient(colorsSpace: colorSpace, colors: dotColors, locations: [0.0, 1.0]) {
    ctx.drawLinearGradient(dGrad, start: CGPoint(x: 262, y: 570), end: CGPoint(x: 360, y: 472), options: [])
}
ctx.restoreGState()

// Subtle camera lens dot in center
ctx.setFillColor(CGColor(red: 0.18, green: 0.28, blue: 0.42, alpha: 0.9))
ctx.fillEllipse(in: CGRect(x: 454, y: 505, width: 32, height: 32))
ctx.setFillColor(CGColor(red: 0.35, green: 0.88, blue: 1.0, alpha: 0.85))
ctx.fillEllipse(in: CGRect(x: 463, y: 514, width: 10, height: 10))

guard let cgImage = ctx.makeImage() else { exit(1) }

func makePNG(from image: CGImage, pixels: Int) -> Data? {
    let cs = CGColorSpaceCreateDeviceRGB()
    guard let scaledCtx = CGContext(
        data: nil,
        width: pixels,
        height: pixels,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }
    scaledCtx.interpolationQuality = .high
    scaledCtx.draw(image, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
    guard let scaled = scaledCtx.makeImage() else { return nil }
    let rep = NSBitmapImageRep(cgImage: scaled)
    return rep.representation(using: .png, properties: [:])
}

if outputPath.lowercased().hasSuffix(".icns") {
    // Standard Apple ICNS container wrapping PNG entries (works reliably without iconutil quirks).
    let entries: [(String, Int)] = [
        ("icp4", 16),   // 16x16
        ("icp5", 32),   // 32x32
        ("ic11", 32),   // 16x16@2x
        ("icp6", 64),   // 64x64
        ("ic12", 64),   // 32x32@2x
        ("ic07", 128),  // 128x128
        ("ic13", 256),  // 128x128@2x
        ("ic08", 256),  // 256x256
        ("ic14", 512),  // 256x256@2x
        ("ic09", 512),  // 512x512
        ("ic10", 1024)  // 512x512@2x
    ]
    var body = Data()
    for (tag, px) in entries {
        guard let png = makePNG(from: cgImage, pixels: px) else { continue }
        body.append(contentsOf: tag.utf8.prefix(4))
        var len = UInt32(png.count + 8).bigEndian
        withUnsafeBytes(of: &len) { body.append(contentsOf: $0) }
        body.append(png)
    }
    var icns = Data("icns".utf8)
    var totalLen = UInt32(body.count + 8).bigEndian
    withUnsafeBytes(of: &totalLen) { icns.append(contentsOf: $0) }
    icns.append(body)
    try icns.write(to: URL(fileURLWithPath: outputPath))
    print("Generated ICNS at \(outputPath) (\(icns.count) bytes)")
} else {
    let rep = NSBitmapImageRep(cgImage: cgImage)
    guard let data = rep.representation(using: .png, properties: [:]) else { exit(1) }
    try data.write(to: URL(fileURLWithPath: outputPath))
    print("Generated icon at \(outputPath)")
}
