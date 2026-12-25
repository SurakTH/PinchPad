import AppKit
import Foundation
import ImageIO

final class IconCache {
    static let shared = IconCache()

    private let memoryCache = NSCache<NSString, NSImage>()
    private var warmCache: [String: NSImage] = [:]
    private let warmLock = NSLock()
    private let diskQueue = DispatchQueue(label: "com.local.pinchpad.iconcache", qos: .utility)
    private let cacheDir: URL

    private init() {
        let fm = FileManager.default
        let base = fm.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches", isDirectory: true)
        cacheDir = base.appendingPathComponent("com.local.pinchpad/icons", isDirectory: true)
        try? fm.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        memoryCache.countLimit = 180

        let dir = cacheDir
        diskQueue.async {
            if let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
                for url in files where url.lastPathComponent.hasPrefix("v2_") {
                    try? FileManager.default.removeItem(at: url)
                }
            }
        }
    }

    func purgeMemoryCache() {
        warmLock.lock()
        warmCache.removeAll()
        warmLock.unlock()
        memoryCache.removeAllObjects()
    }

    func cachedIcon(for app: AppItem) -> NSImage? {
        let key = app.iconCacheKey
        warmLock.lock()
        let warm = warmCache[key]
        warmLock.unlock()
        if let warm {
            return warm
        }
        return memoryCache.object(forKey: key as NSString)
    }

    func prewarmMemory(for apps: [AppItem]) {
        guard !apps.isEmpty else { return }
        diskQueue.async { [weak self] in
            guard let self else { return }
            var loaded: [String: NSImage] = [:]
            loaded.reserveCapacity(apps.count)
            for app in apps {
                let key = app.iconCacheKey
                if let cached = self.cachedIcon(for: app) {
                    loaded[key] = cached
                    continue
                }
                let fileURL = self.cacheDir.appendingPathComponent("\(key).png")
                let image: NSImage = autoreleasepool {
                    if let diskImage = self.loadDiskThumbnail(at: fileURL) {
                        return diskImage
                    }
                    return self.renderAndStoreThumbnail(appPath: app.path, destination: fileURL)
                }
                self.memoryCache.setObject(image, forKey: key as NSString)
                loaded[key] = image
            }
            self.warmLock.lock()
            for (k, v) in loaded {
                self.warmCache[k] = v
            }
            self.warmLock.unlock()
        }
    }

    func trimMemoryCache(keeping apps: [AppItem]) {
        let keepKeys = Set(apps.map(\.iconCacheKey))
        warmLock.lock()
        warmCache = warmCache.filter { keepKeys.contains($0.key) }
        let snapshot = warmCache
        warmLock.unlock()
        memoryCache.removeAllObjects()
        for (k, v) in snapshot {
            memoryCache.setObject(v, forKey: k as NSString)
        }
    }

    func icon(for app: AppItem, completion: @escaping (NSImage) -> Void) {
        if let cached = cachedIcon(for: app) {
            completion(cached)
            return
        }
        let keyStr = app.iconCacheKey
        let key = keyStr as NSString
        let fileURL = cacheDir.appendingPathComponent("\(keyStr).png")

        diskQueue.async { [weak self] in
            guard let self else { return }
            let image: NSImage = autoreleasepool {
                if let diskImage = self.loadDiskThumbnail(at: fileURL) {
                    return diskImage
                }
                return self.renderAndStoreThumbnail(appPath: app.path, destination: fileURL)
            }
            self.memoryCache.setObject(image, forKey: key)
            DispatchQueue.main.async {
                completion(image)
            }
        }
    }

    func cachedMiniIcon(for app: AppItem) -> NSImage? {
        cachedIcon(for: app)
    }

    private func loadDiskThumbnail(at fileURL: URL) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(fileURL as CFURL, nil) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 224,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let cgImg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return NSImage(cgImage: cgImg, size: NSSize(width: 112, height: 112))
    }

    private func renderAndStoreThumbnail(appPath: String, destination: URL) -> NSImage {
        let rawIcon = NSWorkspace.shared.icon(forFile: appPath)
        let pxSize = 224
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

        if let cgImg = rep.cgImage {
            return NSImage(cgImage: cgImg, size: NSSize(width: 112, height: 112))
        }
        let finalImage = NSImage(size: NSSize(width: 112, height: 112))
        finalImage.addRepresentation(rep)
        return finalImage
    }
}
