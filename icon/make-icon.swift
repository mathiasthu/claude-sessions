// Draws the Claude Sessions app icon (1024x1024 PNG).
// Two stacked session cards (one per account) with a swap arrow between them.
// Run: swift icon/make-icon.swift icon/icon-1024.png
import AppKit

let size: CGFloat = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon-1024.png"

func color(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255, alpha: a)
}

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext

// Background squircle (macOS icon grid: 824 px body inside 1024 canvas)
let body = NSRect(x: 100, y: 100, width: 824, height: 824)
let bg = NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185)
ctx.saveGState()
let shadow = NSShadow()
shadow.shadowColor = color(0x000000, 0.28)
shadow.shadowBlurRadius = 28
shadow.shadowOffset = NSSize(width: 0, height: -12)
shadow.set()
color(0x2A1D18).setFill()
bg.fill()
ctx.restoreGState()
ctx.saveGState()
bg.addClip()
NSGradient(colors: [color(0xF08A5D), color(0xD9643A), color(0x9E3D22)],
           atLocations: [0, 0.55, 1], colorSpace: .sRGB)!.draw(in: body, angle: -60)
// soft top highlight
NSGradient(colors: [color(0xFFFFFF, 0.22), color(0xFFFFFF, 0)])!
    .draw(in: NSRect(x: 100, y: 560, width: 824, height: 364), angle: -90)
ctx.restoreGState()

func card(_ r: NSRect, fill: NSColor, lines: NSColor, dot: NSColor) {
    ctx.saveGState()
    let s = NSShadow()
    s.shadowColor = color(0x3B160A, 0.35)
    s.shadowBlurRadius = 30
    s.shadowOffset = NSSize(width: 0, height: -14)
    s.set()
    fill.setFill()
    NSBezierPath(roundedRect: r, xRadius: 56, yRadius: 56).fill()
    ctx.restoreGState()
    // avatar dot + text lines
    dot.setFill()
    NSBezierPath(ovalIn: NSRect(x: r.minX + 52, y: r.maxY - 112, width: 60, height: 60)).fill()
    lines.setFill()
    NSBezierPath(roundedRect: NSRect(x: r.minX + 136, y: r.maxY - 96, width: r.width - 200, height: 28), xRadius: 14, yRadius: 14).fill()
    for (i, w) in [0.78, 0.6, 0.7].enumerated() {
        NSBezierPath(roundedRect: NSRect(x: r.minX + 52, y: r.maxY - 176 - CGFloat(i) * 54,
                                         width: (r.width - 104) * w, height: 22), xRadius: 11, yRadius: 11).fill()
    }
}

// back card (Account 2), front card (Main)
card(NSRect(x: 330, y: 400, width: 470, height: 380), fill: color(0xFFF3EC), lines: color(0xE9C9B8), dot: color(0x5B7CFA))
card(NSRect(x: 224, y: 244, width: 470, height: 380), fill: .white, lines: color(0xE6DCD6), dot: color(0xE0703F))

// swap badge
let badge = NSRect(x: 600, y: 196, width: 236, height: 236)
ctx.saveGState()
let bs = NSShadow()
bs.shadowColor = color(0x3B160A, 0.45)
bs.shadowBlurRadius = 24
bs.shadowOffset = NSSize(width: 0, height: -10)
bs.set()
color(0x2B211D).setFill()
NSBezierPath(ovalIn: badge).fill()
ctx.restoreGState()
if let sym = NSImage(systemSymbolName: "arrow.left.arrow.right", accessibilityDescription: nil)?
    .withSymbolConfiguration(.init(pointSize: 118, weight: .bold)) {
    let tinted = NSImage(size: sym.size, flipped: false) { rect in
        sym.draw(in: rect)
        color(0xFFFFFF).set()
        rect.fill(using: .sourceAtop)
        return true
    }
    let sz = tinted.size
    tinted.draw(in: NSRect(x: badge.midX - sz.width / 2, y: badge.midY - sz.height / 2, width: sz.width, height: sz.height))
}

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
