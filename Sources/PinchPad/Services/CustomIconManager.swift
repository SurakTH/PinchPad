import AppKit
import Foundation

enum CustomIconManager {
    static var customIconURL: URL {
        AppSettings.supportDirectory.appendingPathComponent("custom-icon.png")
    }

    static var hasCustomIcon: Bool {
        FileManager.default.fileExists(atPath: customIconURL.path)
    }

    static func applySavedIconIfNeeded() {
        if hasCustomIcon, let img = NSImage(contentsOf: customIconURL) {
            NSApp.applicationIconImage = img
        } else {
            NSApp.applicationIconImage = nil
        }
    }

    @discardableResult
    static func installCustomIcon(from sourceURL: URL) -> Bool {
        guard let sourceImage = NSImage(contentsOf: sourceURL) else {
            return false
        }

        let pxSize = 256
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pxSize,
            pixelsHigh: pxSize,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return false
        }

        rep.size = NSSize(width: pxSize, height: pxSize)
        NSGraphicsContext.saveGraphicsState()
        if let ctx = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.current = ctx
            ctx.imageInterpolation = .high

            let srcSize = sourceImage.size
            let targetRect: NSRect
            if srcSize.width > 0 && srcSize.height > 0 {
                let scale = min(CGFloat(pxSize) / srcSize.width, CGFloat(pxSize) / srcSize.height)
                let w = srcSize.width * scale
                let h = srcSize.height * scale
                targetRect = NSRect(
                    x: (CGFloat(pxSize) - w) * 0.5,
                    y: (CGFloat(pxSize) - h) * 0.5,
                    width: w,
                    height: h
                )
            } else {
                targetRect = NSRect(x: 0, y: 0, width: pxSize, height: pxSize)
            }

            sourceImage.draw(in: targetRect, from: .zero, operation: .sourceOver, fraction: 1.0)
        }
        NSGraphicsContext.restoreGraphicsState()

        guard let pngData = rep.representation(using: .png, properties: [:]) else {
            return false
        }

        do {
            try FileManager.default.createDirectory(at: AppSettings.supportDirectory, withIntermediateDirectories: true)
            try pngData.write(to: customIconURL, options: .atomic)
            applySavedIconIfNeeded()
            return true
        } catch {
            return false
        }
    }

    static func resetToDefaultIcon() {
        try? FileManager.default.removeItem(at: customIconURL)
        NSApp.applicationIconImage = nil
    }
}
