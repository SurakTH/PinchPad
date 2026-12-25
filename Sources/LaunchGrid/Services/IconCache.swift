import AppKit
import CryptoKit
import Foundation

final class IconCache {
    static let shared = IconCache()

    private let memoryCache = NSCache<NSString, NSImage>()
    private let diskQueue = DispatchQueue(label: "com.local.launchgrid.iconcache", qos: .utility)
    private let cacheDir: URL

    private init() {
        let fm = FileManager.default
        let base = fm.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches", isDirectory: true)
        cacheDir = base.appendingPathComponent("com.local.launchgrid/icons", isDirectory: true)
        try? fm.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        memoryCache.countLimit = 220
    }

    func purgeMemoryCache() {
        memoryCache.removeAllObjects()
    }

    func icon(for app: AppItem, completion: @escaping (NSImage) -> Void) {
        let key = cacheKey(for: app) as NSString
        if let cached = memoryCache.object(forKey: key) {
            completion(cached)
            return
        }

        let fileURL = cacheDir.appendingPathComponent("\(key).png")
        diskQueue.async { [weak self] in
            guard let self else { return }
            let image: NSImage = autoreleasepool {
                if let diskImage = NSImage(contentsOf: fileURL) {
                    diskImage.size = NSSize(width: 64, height: 64)
                    return diskImage
                }
                let rendered = self.renderAndStoreThumbnail(appPath: app.path, destination: fileURL)
                rendered.size = NSSize(width: 64, height: 64)
                return rendered
            }
            self.memoryCache.setObject(image, forKey: key)
            DispatchQueue.main.async {
                completion(image)
            }
        }
    }

    func cachedMiniIcon(for app: AppItem) -> NSImage? {
        let key = cacheKey(for: app) as NSString
        if let cached = memoryCache.object(forKey: key) {
            return cached
        }
        let fileURL = cacheDir.appendingPathComponent("\(key).png")
        if let diskImage = NSImage(contentsOf: fileURL) {
            diskImage.size = NSSize(width: 64, height: 64)
            memoryCache.setObject(diskImage, forKey: key)
            return diskImage
        }
        return nil
    }

    func prewarmDiskCache(for apps: [AppItem]) {
        diskQueue.async { [weak self] in
            guard let self else { return }
            for app in apps {
                autoreleasepool {
                    let key = self.cacheKey(for: app)
                    let fileURL = self.cacheDir.appendingPathComponent("\(key).png")
                    if !FileManager.default.fileExists(atPath: fileURL.path) {
                        _ = self.renderAndStoreThumbnail(appPath: app.path, destination: fileURL)
                    }
                }
            }
        }
    }

    private func renderAndStoreThumbnail(appPath: String, destination: URL) -> NSImage {
        let rawIcon = NSWorkspace.shared.icon(forFile: appPath)
        let pxSize = 128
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
            return rawIcon
        }

        rep.size = NSSize(width: pxSize, height: pxSize)
        NSGraphicsContext.saveGraphicsState()
        if let ctx = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.current = ctx
            ctx.imageInterpolation = .high
            rawIcon.draw(
                in: NSRect(x: 0, y: 0, width: pxSize, height: pxSize),
                from: .zero,
                operation: .sourceOver,
                fraction: 1.0
            )
        }
        NSGraphicsContext.restoreGraphicsState()

        if let pngData = rep.representation(using: .png, properties: [:]) {
            try? pngData.write(to: destination, options: .atomic)
        }

        let finalImage = NSImage(size: NSSize(width: 64, height: 64))
        finalImage.addRepresentation(rep)
        return finalImage
    }

    private func cacheKey(for app: AppItem) -> String {
        let raw = "\(app.path)|\(Int64(app.mtime))"
        let digest = SHA256.hash(data: Data(raw.utf8))
        return digest.prefix(12).map { String(format: "%02x", $0) }.joined()
    }
}
