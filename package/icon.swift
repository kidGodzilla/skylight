// Draws the Skylight app icon: a dark room, the notch in its ceiling, daylight coming down.
// Run from the project folder:  swift package/icon.swift
import AppKit
import CoreImage
import SwiftUI

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Skylite/Assets.xcassets/AppIcon.appiconset")
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let day = (r: 1.0, g: 0.93, b: 0.78)

func canvas(_ size: Int) -> CGContext {
    let c = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.translateBy(x: 0, y: CGFloat(size)); c.scaleBy(x: CGFloat(size) / 1024, y: -CGFloat(size) / 1024)  // 1024 units, y down
    return c
}
func color(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor { CGColor(colorSpace: space, components: [r, g, b, a])! }
func gradient(_ stops: [(Double, CGColor)]) -> CGGradient { CGGradient(colorsSpace: space, colors: stops.map(\.1) as CFArray, locations: stops.map { CGFloat($0.0) })! }
func blurred(_ image: CGImage, _ radius: Double) -> CGImage {
    let ci = CIImage(cgImage: image).clampedToExtent().applyingGaussianBlur(sigma: radius).cropped(to: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    return CIContext(options: [.workingColorSpace: space]).createCGImage(ci, from: ci.extent, format: .RGBA8, colorSpace: space)!
}

/// `small` is for 16 and 32 pixels: a bigger notch, a brighter shaft, no fine lines.
func icon(small: Bool) -> CGImage {
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = RoundedRectangle(cornerRadius: 185.4, style: .continuous).path(in: tile).cgPath
    let notch = small ? CGRect(x: 292, y: 100, width: 440, height: 170) : CGRect(x: 322, y: 100, width: 380, height: 128)
    let sill = notch.maxY, cx = tile.midX
    let c = canvas(1024)

    // The tile and the shadow under it.
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -12), blur: 26, color: color(0, 0, 0, 0.42))
    c.addPath(shape); c.setFillColor(color(0.05, 0.05, 0.05)); c.fillPath()
    c.restoreGState()
    c.saveGState()
    c.addPath(shape); c.clip()
    c.drawLinearGradient(gradient([(0, color(0.135, 0.150, 0.215)), (0.5, color(0.066, 0.072, 0.110)), (1, color(0.024, 0.026, 0.042))]),
                         start: CGPoint(x: 0, y: tile.minY), end: CGPoint(x: 0, y: tile.maxY), options: [])

    // The light, drawn apart so it can be softened.
    func layer(_ blur: Double, _ draw: (CGContext) -> Void) {
        let l = canvas(1024)
        draw(l)
        c.saveGState()
        c.setBlendMode(.plusLighter)
        c.concatenate(CGAffineTransform(translationX: 0, y: 1024).scaledBy(x: 1, y: -1))
        c.draw(blurred(l.makeImage()!, blur), in: CGRect(x: 0, y: 0, width: 1024, height: 1024))
        c.restoreGState()
    }
    func shaft(_ l: CGContext, half: CGFloat, spread: CGFloat, lean: CGFloat = 0, at: CGFloat = 0, _ a: Double) {
        l.saveGState()
        l.move(to: CGPoint(x: cx + at - half, y: sill)); l.addLine(to: CGPoint(x: cx + at + half, y: sill))
        l.addLine(to: CGPoint(x: cx + at + half + spread + lean, y: tile.maxY + 40)); l.addLine(to: CGPoint(x: cx + at - half - spread + lean, y: tile.maxY + 40))
        l.closePath(); l.clip()
        l.drawLinearGradient(gradient([(0, color(day.r, day.g, day.b, a)), (0.4, color(1, 0.84, 0.56, a * 0.5)), (1, color(1, 0.72, 0.40, a * 0.14))]),
                             start: CGPoint(x: 0, y: sill), end: CGPoint(x: 0, y: tile.maxY), options: [.drawsAfterEndLocation])
        l.restoreGState()
    }
    let half = notch.width / 2 - (small ? 40 : 46)
    layer(small ? 22 : 30) { shaft($0, half: half, spread: small ? 150 : 190, small ? 0.85 : 0.55) }
    layer(14) { shaft($0, half: half * 0.86, spread: 90, small ? 0.6 : 0.4) }
    if !small {
        layer(9) { l in
            for (at, w, lean, a) in [(-0.60, 14.0, -150.0, 0.26), (-0.14, 24.0, -40.0, 0.16), (0.36, 12.0, 96.0, 0.28), (0.72, 18.0, 180.0, 0.16)] {
                shaft(l, half: w, spread: w * 3.2, lean: lean, at: half * at, a)
            }
        }
    }
    layer(54) { l in  // Where it lands
        l.setFillColor(color(1, 0.80, 0.50, 0.38))
        l.fillEllipse(in: CGRect(x: cx - 340, y: tile.maxY - 250, width: 680, height: 170))
    }
    layer(small ? 16 : 13) { l in  // The patch of sun on the floor
        l.setFillColor(color(1, 0.90, 0.70, small ? 0.95 : 0.66))
        l.fillEllipse(in: CGRect(x: cx - (small ? 270 : 250), y: tile.maxY - (small ? 230 : 200), width: small ? 540 : 500, height: small ? 120 : 84))
    }
    layer(30) { l in  // Glare at the opening
        l.setFillColor(color(day.r, day.g, day.b, small ? 0.6 : 0.4))
        l.fillEllipse(in: CGRect(x: cx - half, y: sill - 40, width: half * 2, height: 96))
    }

    // The notch, square to the ceiling, round below.
    let r: CGFloat = small ? 60 : 46, ear: CGFloat = small ? 0 : 22
    c.move(to: CGPoint(x: notch.minX - ear, y: notch.minY))
    c.addQuadCurve(to: CGPoint(x: notch.minX, y: notch.minY + ear), control: CGPoint(x: notch.minX, y: notch.minY))
    c.addLine(to: CGPoint(x: notch.minX, y: notch.maxY - r))
    c.addQuadCurve(to: CGPoint(x: notch.minX + r, y: notch.maxY), control: CGPoint(x: notch.minX, y: notch.maxY))
    c.addLine(to: CGPoint(x: notch.maxX - r, y: notch.maxY))
    c.addQuadCurve(to: CGPoint(x: notch.maxX, y: notch.maxY - r), control: CGPoint(x: notch.maxX, y: notch.maxY))
    c.addLine(to: CGPoint(x: notch.maxX, y: notch.minY + ear))
    c.addQuadCurve(to: CGPoint(x: notch.maxX + ear, y: notch.minY), control: CGPoint(x: notch.maxX, y: notch.minY))
    c.closePath(); c.setFillColor(color(0, 0, 0)); c.fillPath()

    // The lit edge of the opening.
    let line = CGRect(x: notch.minX + r * 0.8, y: sill - (small ? 14 : 5), width: notch.width - r * 1.6, height: small ? 26 : 9)
    c.saveGState()
    c.clip(to: line)
    c.drawLinearGradient(gradient([(0, color(day.r, day.g, day.b, 0)), (0.18, color(1, 0.97, 0.90)), (0.82, color(1, 0.97, 0.90)), (1, color(day.r, day.g, day.b, 0))]),
                         start: CGPoint(x: line.minX, y: 0), end: CGPoint(x: line.maxX, y: 0), options: [])
    c.restoreGState()
    c.restoreGState()

    // Glass: a bright rim at the top, a faint one all round.
    if !small {
        c.saveGState()
        c.addPath(shape); c.clip()
        c.addPath(RoundedRectangle(cornerRadius: 185.4 - 3, style: .continuous).path(in: tile.insetBy(dx: 3, dy: 3)).cgPath)
        c.setLineWidth(6); c.replacePathWithStrokedPath(); c.clip()
        c.drawLinearGradient(gradient([(0, color(1, 1, 1, 0.30)), (0.35, color(1, 1, 1, 0.05)), (0.8, color(1, 1, 1, 0.03)), (1, color(1, 0.9, 0.7, 0.16))]),
                             start: CGPoint(x: 0, y: tile.minY), end: CGPoint(x: 0, y: tile.maxY), options: [])
        c.restoreGState()
    }
    return c.makeImage()!
}

func write(_ image: CGImage, _ size: Int, _ name: String) {
    let c = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.interpolationQuality = .high
    c.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
    try! NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(name))
}

try! FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
let (big, little) = (icon(small: false), icon(small: true))
var images: [String] = []
for (points, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let px = points * scale, name = "icon_\(px).png"
    write(px <= 32 ? little : big, px, name)
    images.append("    { \"idiom\" : \"mac\", \"size\" : \"\(points)x\(points)\", \"scale\" : \"\(scale)x\", \"filename\" : \"\(name)\" }")
}
try! "{\n  \"images\" : [\n\(images.joined(separator: ",\n"))\n  ],\n  \"info\" : { \"author\" : \"xcode\", \"version\" : 1 }\n}\n".write(to: out.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
let catalog = out.deletingLastPathComponent().appendingPathComponent("Contents.json")
if !FileManager.default.fileExists(atPath: catalog.path) { try! "{\n  \"info\" : { \"author\" : \"xcode\", \"version\" : 1 }\n}\n".write(to: catalog, atomically: true, encoding: .utf8) }
print("Wrote \(out.path)")
