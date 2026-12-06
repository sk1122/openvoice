// Generates assets/logo.png and assets/AppIcon.icns.
// Run from the repo root:  swift scripts/make-icon.swift
// Colors match Theme.accent / Theme.accent2 in Views.swift.
import AppKit

let top = NSColor(srgbRed: 1.0, green: 0.36, blue: 0.42, alpha: 1)      // #FF5C6B
let bottom = NSColor(srgbRed: 1.0, green: 0.56, blue: 0.36, alpha: 1)   // #FF8F5C
let barHeights: [CGFloat] = [190, 390, 590, 750, 590, 390, 190]          // in a 1024 design grid
let barWidth: CGFloat = 66
let barGap: CGFloat = 38

func render(px: Int, inset: Bool) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px)
    let pad = inset ? s * 100 / 1024 : 0
    let rect = NSRect(x: pad, y: pad, width: s - 2 * pad, height: s - 2 * pad)
    let path = NSBezierPath(roundedRect: rect, xRadius: rect.width * 0.2237, yRadius: rect.width * 0.2237)

    if inset {
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
        shadow.shadowOffset = NSSize(width: 0, height: -s * 0.012)
        shadow.shadowBlurRadius = s * 0.025
        shadow.set()
        NSColor.black.setFill()
        path.fill()
        NSGraphicsContext.restoreGraphicsState()
    }

    NSGraphicsContext.saveGraphicsState()
    path.addClip()
    NSGradient(starting: top, ending: bottom)!.draw(in: rect, angle: -45)
    // soft highlight across the top
    let glow = NSRect(x: rect.minX, y: rect.midY, width: rect.width, height: rect.height / 2)
    NSGradient(starting: NSColor.white.withAlphaComponent(0.20), ending: NSColor.white.withAlphaComponent(0))!
        .draw(in: glow, angle: -90)

    let u = rect.width / 1024
    let total = CGFloat(barHeights.count) * barWidth + CGFloat(barHeights.count - 1) * barGap
    var x = rect.midX - total * u / 2
    for h in barHeights {
        let bar = NSRect(x: x, y: rect.midY - h * u / 2, width: barWidth * u, height: h * u)
        let pill = NSBezierPath(roundedRect: bar, xRadius: barWidth * u / 2, yRadius: barWidth * u / 2)
        NSColor.white.withAlphaComponent(0.97).setFill()
        pill.fill()
        x += (barWidth + barGap) * u
    }
    NSGraphicsContext.restoreGraphicsState()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let fm = FileManager.default
try? fm.createDirectory(atPath: "assets", withIntermediateDirectories: true)
try render(px: 1024, inset: false).write(to: URL(fileURLWithPath: "assets/logo.png"))

let iconset = "assets/AppIcon.iconset"
try? fm.removeItem(atPath: iconset)
try fm.createDirectory(atPath: iconset, withIntermediateDirectories: true)
for (name, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128), ("128x128@2x", 256),
                   ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
    try render(px: px, inset: true).write(to: URL(fileURLWithPath: "\(iconset)/icon_\(name).png"))
}
let task = Process()
task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
task.arguments = ["-c", "icns", iconset, "-o", "assets/AppIcon.icns"]
try task.run(); task.waitUntilExit()
try? fm.removeItem(atPath: iconset)
print("wrote assets/logo.png and assets/AppIcon.icns")
