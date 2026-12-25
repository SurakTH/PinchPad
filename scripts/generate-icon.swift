import AppKit
import Foundation
import WebKit

let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Resources"
let svgPath = "\(outDir)/PinchPad.svg"
let iconsetPath = "\(outDir)/AppIcon.iconset"
let icnsPath = "\(outDir)/AppIcon.icns"
let masterPath = "\(outDir)/master_1024.png"

let fm = FileManager.default
guard let svgData = try? String(contentsOfFile: svgPath, encoding: .utf8) else {
    fputs("Missing SVG at \(svgPath)\n", stderr)
    exit(1)
}

try? fm.removeItem(atPath: iconsetPath)
try fm.createDirectory(atPath: iconsetPath, withIntermediateDirectories: true)

final class SVGRenderer: NSObject, WKNavigationDelegate {
    private let webView: WKWebView
    private let done: () -> Void

    init(svgContent: String, done: @escaping () -> Void) {
        self.done = done
        let config = WKWebViewConfiguration()
        self.webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 1024, height: 1024), configuration: config)
        super.init()
        webView.navigationDelegate = self
        webView.setValue(false, forKey: "drawsBackground")

        let html = """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8">
        <style>
          html, body {
            margin: 0;
            padding: 0;
            width: 1024px;
            height: 1024px;
            background: transparent;
            overflow: hidden;
          }
          svg {
            display: block;
            width: 1024px;
            height: 1024px;
          }
        </style>
        </head>
        <body>\(svgContent)</body>
        </html>
        """
        webView.loadHTMLString(html, baseURL: nil)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        let snapConfig = WKSnapshotConfiguration()
        snapConfig.rect = CGRect(x: 0, y: 0, width: 1024, height: 1024)
        snapConfig.snapshotWidth = 1024

        webView.takeSnapshot(with: snapConfig) { [weak self] image, error in
            guard let self else { return }
            if let error {
                fputs("WKSnapshot error: \(error)\n", stderr)
                exit(1)
            }
            guard let image,
                  let tiff = image.tiffRepresentation,
                  let rep = NSBitmapImageRep(data: tiff) else {
                fputs("Failed to convert snapshot to PNG\n", stderr)
                exit(1)
            }
            // Ensure exact 1024x1024 RGBA bitmap
            guard let exactRep = NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: 1024,
                pixelsHigh: 1024,
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
            ) else {
                exit(1)
            }
            exactRep.size = NSSize(width: 1024, height: 1024)
            NSGraphicsContext.saveGraphicsState()
            if let ctx = NSGraphicsContext(bitmapImageRep: exactRep) {
                NSGraphicsContext.current = ctx
                ctx.imageInterpolation = .high
                rep.draw(in: NSRect(x: 0, y: 0, width: 1024, height: 1024))
            }
            NSGraphicsContext.restoreGraphicsState()

            if let png = exactRep.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: masterPath))
            }
            self.done()
        }
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)

var finished = false
let renderer = SVGRenderer(svgContent: svgData) {
    finished = true
    CFRunLoopStop(CFRunLoopGetMain())
}
_ = renderer

let timeout = Date(timeIntervalSinceNow: 15)
while !finished && Date() < timeout {
    RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.05))
}

guard finished, fm.fileExists(atPath: masterPath) else {
    fputs("Timed out rendering SVG\n", stderr)
    exit(1)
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
print("Generated \(icnsPath) from \(svgPath)")
