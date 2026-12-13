#!/usr/bin/env swift
// make-icon.swift — draws the GridDesk app icon with CoreGraphics and builds AppIcon.icns.
//
// Usage:
//   swift scripts/make-icon.swift [--icns <path>] [--png <path>] [--png-size <px>]
//
// Defaults: --icns Resources/AppIcon.icns (relative to the repo root).
// The icon: a macOS-style rounded square with a blue gradient and a 3×3 grid of
// "desktop icon" tiles whose left column is highlighted — a left-aligned desktop grid.

import AppKit
import CoreGraphics
import Foundation
import ImageIO

// MARK: - Arguments

let scriptURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
let repoRoot = scriptURL.deletingLastPathComponent().deletingLastPathComponent()

var icnsPath = repoRoot.appendingPathComponent("Resources/AppIcon.icns").path
var pngPath: String? = nil
var pngSize = 512

var args = Array(CommandLine.arguments.dropFirst())
while !args.isEmpty {
    let arg = args.removeFirst()
    switch arg {
    case "--icns": icnsPath = args.removeFirst()
    case "--png": pngPath = args.removeFirst()
    case "--png-size": pngSize = Int(args.removeFirst()) ?? 512
    case "-h", "--help":
        print("usage: make-icon.swift [--icns <path>] [--png <path>] [--png-size <px>]")
        exit(0)
    default:
        FileHandle.standardError.write("unknown argument: \(arg)\n".data(using: .utf8)!)
        exit(2)
    }
}

// MARK: - Drawing

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

func linearGradient(_ ctx: CGContext, colors: [CGColor], from: CGPoint, to: CGPoint) {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)!
    ctx.drawLinearGradient(gradient, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

func roundedRect(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

/// Draws the icon on a 1024×1024 design canvas (y axis pointing down), scaled to `pixels`.
func renderIcon(pixels: Int) -> CGImage {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(
        data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    ctx.interpolationQuality = .high
    ctx.setShouldAntialias(true)

    let s = CGFloat(pixels) / 1024
    ctx.translateBy(x: 0, y: CGFloat(pixels))
    ctx.scaleBy(x: s, y: -s)

    // Base plate: Apple's macOS grid — 824pt square inset 100pt, ~185pt corner radius.
    let plate = CGRect(x: 100, y: 100, width: 824, height: 824)
    let platePath = roundedRect(plate, 185)

    // Soft drop shadow (skipped at tiny sizes where it only adds mud).
    if pixels >= 64 {
        ctx.saveGState()
        // Shadow parameters are in device space (y up), so scale them and point them down.
        ctx.setShadow(offset: CGSize(width: 0, height: -12 * s), blur: 28 * s, color: rgb(0x000000, 0.30))
        ctx.addPath(platePath)
        ctx.setFillColor(rgb(0x1B3C8C))
        ctx.fillPath()
        ctx.restoreGState()
    }

    // Background gradient.
    ctx.saveGState()
    ctx.addPath(platePath)
    ctx.clip()
    linearGradient(ctx, colors: [rgb(0x4E8DF7), rgb(0x2B5FD9), rgb(0x1C3D99)],
                   from: CGPoint(x: 512, y: 100), to: CGPoint(x: 512, y: 924))
    // Glossy top sheen.
    linearGradient(ctx, colors: [rgb(0xFFFFFF, 0.18), rgb(0xFFFFFF, 0)],
                   from: CGPoint(x: 512, y: 100), to: CGPoint(x: 512, y: 520))
    ctx.restoreGState()

    // Hairline inner border.
    ctx.saveGState()
    ctx.addPath(roundedRect(plate.insetBy(dx: 3, dy: 3), 182))
    ctx.setStrokeColor(rgb(0xFFFFFF, 0.22))
    ctx.setLineWidth(6)
    ctx.strokePath()
    ctx.restoreGState()

    // 3×3 grid of desktop icons: tile + label bar, column-major from the top-left.
    let tile: CGFloat = 138
    let labelGap: CGFloat = 18
    let labelHeight: CGFloat = 20
    let cellHeight = tile + labelGap + labelHeight
    let colGap: CGFloat = 70
    let rowGap: CGFloat = 50
    let gridWidth = tile * 3 + colGap * 2
    let gridHeight = cellHeight * 3 + rowGap * 2
    let originX = plate.midX - gridWidth / 2
    let originY = plate.midY - gridHeight / 2 + 4
    let detailed = pixels >= 32

    for col in 0..<3 {
        for row in 0..<3 {
            let x = originX + CGFloat(col) * (tile + colGap)
            let y = originY + CGFloat(row) * (cellHeight + rowGap)
            let tileRect = CGRect(x: x, y: y, width: tile, height: tile)
            let labelWidth = tile * (row == 1 ? 0.78 : 0.92)
            let labelRect = CGRect(x: x + (tile - labelWidth) / 2, y: y + tile + labelGap,
                                   width: labelWidth, height: labelHeight)
            let highlighted = col == 0

            if highlighted {
                // Warm, bright tile with a soft glow.
                ctx.saveGState()
                if detailed {
                    ctx.setShadow(offset: CGSize(width: 0, height: -8 * s), blur: 18 * s, color: rgb(0x0A1A4A, 0.45))
                }
                ctx.addPath(roundedRect(tileRect, 34))
                ctx.setFillColor(rgb(0xFF8A2A))
                ctx.fillPath()
                ctx.restoreGState()

                ctx.saveGState()
                ctx.addPath(roundedRect(tileRect, 34))
                ctx.clip()
                linearGradient(ctx, colors: [rgb(0xFFC069), rgb(0xFF7A1A)],
                               from: CGPoint(x: x, y: y), to: CGPoint(x: x, y: y + tile))
                if detailed {
                    // Folder-ish tab hint in the corner.
                    ctx.addPath(roundedRect(CGRect(x: x + 24, y: y + 28, width: 52, height: 14), 7))
                    ctx.setFillColor(rgb(0xFFFFFF, 0.55))
                    ctx.fillPath()
                }
                ctx.restoreGState()

                if detailed {
                    ctx.addPath(roundedRect(labelRect, labelHeight / 2))
                    ctx.setFillColor(rgb(0xFFFFFF, 0.92))
                    ctx.fillPath()
                }
            } else {
                ctx.addPath(roundedRect(tileRect, 34))
                ctx.setFillColor(rgb(0xFFFFFF, 0.17))
                ctx.fillPath()
                if detailed {
                    ctx.addPath(roundedRect(tileRect.insetBy(dx: 1.5, dy: 1.5), 33))
                    ctx.setStrokeColor(rgb(0xFFFFFF, 0.22))
                    ctx.setLineWidth(3)
                    ctx.strokePath()

                    ctx.addPath(roundedRect(labelRect, labelHeight / 2))
                    ctx.setFillColor(rgb(0xFFFFFF, 0.20))
                    ctx.fillPath()
                }
            }
        }
    }

    return ctx.makeImage()!
}

func writePNG(_ image: CGImage, to path: String) throws {
    let url = URL(fileURLWithPath: path)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else {
        throw NSError(domain: "make-icon", code: 1, userInfo: [NSLocalizedDescriptionKey: "cannot create \(path)"])
    }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else {
        throw NSError(domain: "make-icon", code: 2, userInfo: [NSLocalizedDescriptionKey: "cannot write \(path)"])
    }
}

// MARK: - Iconset + icns

let fm = FileManager.default
let workDir = fm.temporaryDirectory.appendingPathComponent("GridDesk-icon-\(ProcessInfo.processInfo.processIdentifier)")
let iconset = workDir.appendingPathComponent("AppIcon.iconset")
try? fm.removeItem(at: workDir)
try fm.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? fm.removeItem(at: workDir) }

var cache: [Int: CGImage] = [:]
func image(_ px: Int) -> CGImage {
    if let img = cache[px] { return img }
    let img = renderIcon(pixels: px)
    cache[px] = img
    return img
}

for base in [16, 32, 128, 256, 512] {
    try writePNG(image(base), to: iconset.appendingPathComponent("icon_\(base)x\(base).png").path)
    try writePNG(image(base * 2), to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png").path)
}

try fm.createDirectory(at: URL(fileURLWithPath: icnsPath).deletingLastPathComponent(), withIntermediateDirectories: true)
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", icnsPath]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else {
    FileHandle.standardError.write("iconutil failed (status \(iconutil.terminationStatus))\n".data(using: .utf8)!)
    exit(1)
}
print("wrote \(icnsPath)")

if let pngPath {
    try writePNG(image(pngSize), to: pngPath)
    print("wrote \(pngPath)")
}
