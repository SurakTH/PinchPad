import AppKit
import CryptoKit
import Foundation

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
        memoryCache.countLimit = 200
    }

    func purgeMemoryCache() {
        warmLock.lock()
        warmCache.removeAll()
        warmLock.unlock()
        memoryCache.removeAllObjects()
    }

    func cachedIcon(for app: AppItem) -> NSImage? {
        let key = cacheKey(for: app)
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
                let key = self.cacheKey(for: app)
                if let cached = self.cachedIcon(for: app) {
                    loaded[key] = cached
                    continue
                }
                let fileURL = self.cacheDir.appendingPathComponent("\(key).png")
                let image: NSImage = autoreleasepool {
                    if let diskImage = NSImage(contentsOf: fileURL) {
                        diskImage.size = NSSize(width: 128, height: 128)
                        return diskImage
                    }
                    let rendered = self.renderAndStoreThumbnail(appPath: app.path, destination: fileURL)
                    rendered.size = NSSize(width: 128, height: 128)
                    return rendered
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
        let keepKeys = Set(apps.map { cacheKey(for: $0) })
        warmLock.lock()
        warmCache = warmCache.filter { keepKeys.contains($0.key) }
        warmLock.unlock()
        memoryCache.removeAllObjects()
        warmLock.lock()
        let snapshot = warmCache
        warmLock.unlock()
        for (k, v) in snapshot {
            memoryCache.setObject(v, forKey: k as NSString)
        }
    }

    func icon(for app: AppItem, completion: @escaping (NSImage) -> Void) {
        let keyStr = cacheKey(for: app)
        if let cached = cachedIcon(for: app) {
            completion(cached)
            return
        }
        let key = keyStr as NSString

        let fileURL = cacheDir.appendingPathComponent("\(key).png")
        diskQueue.async { [weak self] in
            guard let self else { return }
            let image: NSImage = autoreleasepool {
                if let diskImage = NSImage(contentsOf: fileURL) {
                    diskImage.size = NSSize(width: 128, height: 128)
                    return diskImage
                }
                let rendered = self.renderAndStoreThumbnail(appPath: app.path, destination: fileURL)
                rendered.size = NSSize(width: 128, height: 128)
                return rendered
            }
            self.memoryCache.setObject(image, forKey: key)
            DispatchQueue.main.async {
                completion(image)
            }
        }
    }

    func cachedMiniIcon(for app: AppItem) -> NSImage? {
        if let cached = cachedIcon(for: app) {
            return cached
        }
        let key = cacheKey(for: app) as NSString
        let fileURL = cacheDir.appendingPathComponent("\(key).png")
        if let diskImage = NSImage(contentsOf: fileURL) {
            diskImage.size = NSSize(width: 128, height: 128)
            memoryCache.setObject(diskImage, forKey: key)
            return diskImage
        }
        return nil
    }

    private func renderAndStoreThumbnail(appPath: String, destination: URL) -> NSImage {
        let rawIcon = NSWorkspace.shared.icon(forFile: appPath)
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

        let finalImage = NSImage(size: NSSize(width: 128, height: 128))
        finalImage.addRepresentation(rep)
        return finalImage
    }

    private func cacheKey(for app: AppItem) -> String {
        let raw = "v2|\(app.path)|\(Int64(app.mtime))"
        let digest = SHA256.hash(data: Data(raw.utf8))
        let hex = digest.prefix(12).map { String(format: "%02x", $0) }.joined()
        return "v2_\(hex)"
    }
}
