// M-Note — a native macOS Markdown editor and viewer.
// Copyright (C) 2026 thenetworkinglab
// SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)

// Draws the M-Note app icon (1024x1024 PNG): a bold "M" next to a spiral notepad.
// Usage: swift make_icon.swift out.png [--ios | --logo]
//   --ios   full-bleed and opaque, for the iPhone icon
//   --logo  just the "M" and notepad on a clear background, for the iPhone launch screen
import AppKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon_1024.png"
let ios = CommandLine.arguments.contains("--ios")
let logo = CommandLine.arguments.contains("--logo")
let px = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

func rgb(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> NSColor {
    NSColor(calibratedRed: r, green: g, blue: b, alpha: a)
}
func withShadow(blur: Double, dy: Double, alpha: Double, _ draw: () -> Void) {
    NSGraphicsContext.saveGraphicsState()
    let s = NSShadow()
    s.shadowColor = NSColor.black.withAlphaComponent(alpha)
    s.shadowBlurRadius = blur
    s.shadowOffset = NSSize(width: 0, height: -dy)
    s.set()
    draw()
    NSGraphicsContext.restoreGraphicsState()
}

// Squircle body on Apple's icon grid (824pt body, 100pt margins)
let body = NSRect(x: 100, y: 100, width: 824, height: 824)
let bodyPath = NSBezierPath(roundedRect: body, xRadius: 186, yRadius: 186)
let blue = NSGradient(starting: rgb(0.22, 0.50, 0.92), ending: rgb(0.10, 0.27, 0.62))!
if ios || logo {
    if ios { blue.draw(in: NSRect(x: 0, y: 0, width: px, height: px), angle: -90) }
    // scale the artwork up to where the Mac icon's margins were
    let grow = NSAffineTransform()
    grow.translateX(by: 512, yBy: 512)
    grow.scale(by: 1024.0 / 824.0)
    grow.translateX(by: -512, yBy: -512)
    grow.concat()
} else {
    withShadow(blur: 24, dy: 10, alpha: 0.28) { NSColor.white.setFill(); bodyPath.fill() }
    blue.draw(in: bodyPath, angle: -90)
}

// ---- Notepad (right), tilted slightly ----
NSGraphicsContext.saveGraphicsState()
let tilt = NSAffineTransform()
tilt.translateX(by: 690, yBy: 470)
tilt.rotate(byDegrees: -7)
tilt.concat()
// pad in local coords centred on (0,0)
let padW = 300.0, padH = 440.0
let pad = NSRect(x: -padW / 2, y: -padH / 2, width: padW, height: padH)
let padPath = NSBezierPath(roundedRect: pad, xRadius: 26, yRadius: 26)
withShadow(blur: 28, dy: 14, alpha: 0.35) { rgb(1.0, 0.97, 0.80).setFill(); padPath.fill() }
NSGradient(starting: rgb(1.0, 0.98, 0.86), ending: rgb(0.98, 0.92, 0.70))!.draw(in: padPath, angle: -90)

// header band
let bandH = 70.0
NSGraphicsContext.saveGraphicsState()
padPath.addClip()
rgb(0.93, 0.33, 0.28).setFill()
NSRect(x: pad.minX, y: pad.maxY - bandH, width: padW, height: bandH).fill()
// ruled lines
rgb(0.35, 0.55, 0.85, 0.55).setStroke()
var y = pad.maxY - bandH - 58
while y > pad.minY + 30 {
    let l = NSBezierPath()
    l.move(to: NSPoint(x: pad.minX + 30, y: y)); l.line(to: NSPoint(x: pad.maxX - 30, y: y))
    l.lineWidth = 6
    l.stroke()
    y -= 50
}
// margin line
rgb(0.90, 0.35, 0.35, 0.55).setStroke()
let margin = NSBezierPath()
margin.move(to: NSPoint(x: pad.minX + 62, y: pad.maxY - bandH)); margin.line(to: NSPoint(x: pad.minX + 62, y: pad.minY))
margin.lineWidth = 5
margin.stroke()
NSGraphicsContext.restoreGraphicsState()

// spiral rings across the top
for i in 0..<5 {
    let cx = pad.minX + 50 + Double(i) * 50
    let hole = NSRect(x: cx - 11, y: pad.maxY - 42, width: 22, height: 22)
    rgb(0.10, 0.27, 0.62).setFill()
    NSBezierPath(ovalIn: hole).fill()
    let ring = NSBezierPath(roundedRect: NSRect(x: cx - 9, y: pad.maxY - 32, width: 18, height: 64),
                            xRadius: 9, yRadius: 9)
    withShadow(blur: 4, dy: 2, alpha: 0.3) {
        NSGradient(starting: rgb(0.92, 0.93, 0.95), ending: rgb(0.62, 0.65, 0.70))!.draw(in: ring, angle: 0)
    }
}
NSGraphicsContext.restoreGraphicsState()

// ---- "M" (left) ----
// Classic serif M: New York (the system serif), falling back to Times if unavailable
let baseFont = NSFont.systemFont(ofSize: 380, weight: .heavy)
let font = baseFont.fontDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: 380) }
    ?? NSFont(name: "Times-Bold", size: 380)!
let m = NSAttributedString(string: "M", attributes: [.font: font, .foregroundColor: NSColor.white])
let ms = m.size()
withShadow(blur: 18, dy: 8, alpha: 0.30) {
    m.draw(at: NSPoint(x: 312 - ms.width / 2, y: 512 - ms.height / 2 - 10))
}

NSGraphicsContext.restoreGraphicsState()
var final = rep
if ios {   // iPhone icons must not have an alpha channel
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    ctx.draw(rep.cgImage!, in: CGRect(x: 0, y: 0, width: px, height: px))
    final = NSBitmapImageRep(cgImage: ctx.makeImage()!)
}
try! final.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
