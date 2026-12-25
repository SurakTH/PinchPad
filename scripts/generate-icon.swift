import AppKit
import CoreGraphics
import Foundation

let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Resources"
let iconsetPath = "\(outDir)/AppIcon.iconset"
let icnsPath = "\(outDir)/AppIcon.icns"

let fm = FileManager.default
try? fm.removeItem(atPath: iconsetPath)
try fm.createDirectory(atPath: iconsetPath, withIntermediateDirectories: true)

func renderIcon(pixelSize: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(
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
    )!
    rep.size = NSSize(width: pixelSize, height: pixelSize)

    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx
    let cg = ctx.cgContext
    let s = CGFloat(pixelSize)

    // macOS app icon safe inset (~10% margin)
    let inset = s * 0.095
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let corner = rect.width * 0.225

    // Subtle drop shadow
    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -s * 0.015), blur: s * 0.03, color: NSColor.black.withAlphaComponent(0.35).cgColor)
    let basePath = CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)
    cg.addPath(basePath)
    cg.setFillColor(NSColor(calibratedWhite: 0.14, alpha: 1.0).cgColor)
    cg.fillPath()
    cg.restoreGState()

    // Clip to squircle & paint frosted dark glass gradient
    cg.saveGState()
    cg.addPath(basePath)
    cg.clip()

    let cs = CGColorSpaceCreateDeviceRGB()
    let bgColors = [
        NSColor(calibratedRed: 0.16, green: 0.18, blue: 0.24, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.09, green: 0.10, blue: 0.14, alpha: 1.0).cgColor
    ] as CFArray
    if let grad = CGGradient(colorsSpace: cs, colors: bgColors, locations: [0.0, 1.0]) {
        cg.drawLinearGradient(grad, start: CGPoint(x: rect.midX, y: rect.maxY), end: CGPoint(x: rect.midX, y: rect.minY), options: [])
    }

    // Specular rim highlight
    cg.addPath(basePath)
    cg.setStrokeColor(NSColor.white.withAlphaComponent(0.28).cgColor)
    cg.setLineWidth(max(1.0, s * 0.012))
    cg.strokePath()

    // 3x3 colorful rounded tiles inside
    let tileColors: [NSColor] = [
        NSColor(calibratedRed: 0.99, green: 0.37, blue: 0.34, alpha: 1.0),
        NSColor(calibratedRed: 1.00, green: 0.62, blue: 0.22, alpha: 1.0),
        NSColor(calibratedRed: 0.98, green: 0.82, blue: 0.25, alpha: 1.0),
        NSColor(calibratedRed: 0.28, green: 0.84, blue: 0.45, alpha: 1.0),
        NSColor(calibratedRed: 0.22, green: 0.78, blue: 0.88, alpha: 1.0),
        NSColor(calibratedRed: 0.20, green: 0.54, blue: 0.98, alpha: 1.0),
        NSColor(calibratedRed: 0.56, green: 0.42, blue: 0.98, alpha: 1.0),
        NSColor(calibratedRed: 0.92, green: 0.38, blue: 0.76, alpha: 1.0),
        NSColor(calibratedRed: 0.90, green: 0.93, blue: 0.97, alpha: 1.0)
    ]

    let innerPad = rect.width * 0.16
    let gap = rect.width * 0.065
    let tileSize = (rect.width - innerPad * 2 - gap * 2) / 3.0
    let tileRadius = tileSize * 0.26

    for idx in 0..<9 {
        let col = idx % 3
        let row = idx / 3
        let tx = rect.minX + innerPad + CGFloat(col) * (tileSize + gap)
        let ty = rect.maxY - innerPad - CGFloat(row + 1) * tileSize - CGFloat(row) * gap
        let tRect = CGRect(x: tx, y: ty, width: tileSize, height: tileSize)
        let tPath = CGPath(roundedRect: tRect, cornerWidth: tileRadius, cornerHeight: tileRadius, transform: nil)
        cg.addPath(tPath)
        cg.setFillColor(tileColors[idx].cgColor)
        cg.fillPath()

        // Subtle top gloss on each tile
        cg.addPath(tPath)
        cg.setStrokeColor(NSColor.white.withAlphaComponent(0.32).cgColor)
        cg.setLineWidth(max(0.5, s * 0.004))
        cg.strokePath()
    }

    cg.restoreGState()
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let masterPath = "\(outDir)/master_1024.png"
let masterRep = renderIcon(pixelSize: 1024)
if let png = masterRep.representation(using: .png, properties: [:]) {
    try png.write(to: URL(fileURLWithPath: masterPath))
}

let sizes: [(Int, String)] = [
    (16, "icon_16x16.png"),
    (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"),
    (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"),
    (1024, "icon_512x512@2x.png")
]

for (px, filename) in sizes {
    let dest = "\(iconsetPath)/\(filename)"
    if px == 1024 {
        try fm.copyItem(atPath: masterPath, toPath: dest)
    } else {
        let sips = Process()
        sips.executableURL = URL(fileURLWithPath: "/usr/bin/sips")
        sips.arguments = ["-z", "\(px)", "\(px)", masterPath, "--out", dest]
        sips.standardOutput = Pipe()
        sips.standardError = Pipe()
        try sips.run()
        sips.waitUntilExit()
    }
}
try? fm.removeItem(atPath: masterPath)

let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", iconsetPath, "-o", icnsPath]
try proc.run()
proc.waitUntilExit()

if proc.terminationStatus != 0 {
    fputs("iconutil failed with status \(proc.terminationStatus)\n", stderr)
    exit(1)
}
try? fm.removeItem(atPath: iconsetPath)
print("Generated \(icnsPath)")
