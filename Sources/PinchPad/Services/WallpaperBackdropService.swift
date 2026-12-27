import Accelerate
import AppKit
import ImageIO

enum WallpaperBackdropService {
    private static var cache: [String: CGImage] = [:]
    private static var cacheOrder: [String] = []
    private static let maxEntries = 4
    private static let lock = NSLock()
    private static let prewarmQueue = DispatchQueue(label: "com.local.pinchpad.wallpaper", qos: .utility)

    static func prewarm(for screens: [NSScreen]) {
        let urls: [URL] = screens.compactMap { NSWorkspace.shared.desktopImageURL(for: $0) }
        guard !urls.isEmpty else { return }
        prewarmQueue.async {
            for url in urls {
                _ = blurredWallpaper(at: url)
            }
        }
    }

    static func purgeCache() {
        lock.lock()
        cache.removeAll()
        cacheOrder.removeAll()
        lock.unlock()
    }

    static func blurredWallpaper(for screen: NSScreen) -> CGImage? {
        guard let url = NSWorkspace.shared.desktopImageURL(for: screen) else {
            return nil
        }
        return blurredWallpaper(at: url)
    }

    private static func blurredWallpaper(at url: URL) -> CGImage? {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue else {
            return nil
        }

        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let mtime = (attrs?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let key = "\(url.path)|\(Int64(mtime))"

        lock.lock()
        let cached = cache[key]
        lock.unlock()
        if let cached {
            return cached
        }

        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return nil
        }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 480
        ]

        guard let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }

        let width = thumb.width
        let height = thumb.height
        guard width > 4, height > 4 else { return nil }

        let bytesPerRow = width * 4
        let byteCount = height * bytesPerRow
        guard let dataA = malloc(byteCount), let dataB = malloc(byteCount) else {
            return nil
        }
        defer {
            free(dataA)
            free(dataB)
        }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

        guard let ctxA = CGContext(
            data: dataA,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }
        ctxA.interpolationQuality = .medium
        ctxA.draw(thumb, in: CGRect(x: 0, y: 0, width: width, height: height))

        var bufA = vImage_Buffer(data: dataA, height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: bytesPerRow)
        var bufB = vImage_Buffer(data: dataB, height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: bytesPerRow)

        let kernel: UInt32 = 35
        let tempSize = vImageTentConvolve_ARGB8888(
            &bufA, &bufB, nil, 0, 0, kernel, kernel, nil,
            vImage_Flags(kvImageGetTempBufferSize | kvImageEdgeExtend)
        )
        let tempBuffer = (tempSize > 0) ? malloc(tempSize) : nil
        defer {
            if let tempBuffer { free(tempBuffer) }
        }

        vImageTentConvolve_ARGB8888(&bufA, &bufB, tempBuffer, 0, 0, kernel, kernel, nil, vImage_Flags(kvImageEdgeExtend))
        vImageTentConvolve_ARGB8888(&bufB, &bufA, tempBuffer, 0, 0, kernel, kernel, nil, vImage_Flags(kvImageEdgeExtend))

        // Color matrix: saturation 1.15, contrast 1.03, brightness -0.05 (Rec. 709 luma weights)
        let sat = 1.15
        let con = 1.03
        let bri = -0.05
        let wR = 0.2126
        let wG = 0.7152
        let wB = 0.0722
        let invSat = 1.0 - sat

        func m(_ w: Double, diag: Bool) -> Int16 {
            let val = con * (invSat * w + (diag ? sat : 0.0))
            return Int16((val * 1000.0).rounded())
        }

        // Column-major: matrix[src * 4 + dst]
        var matrix: [Int16] = [
            1000, 0, 0, 0,
            0, m(wR, diag: true),  m(wR, diag: false), m(wR, diag: false),
            0, m(wG, diag: false), m(wG, diag: true),  m(wG, diag: false),
            0, m(wB, diag: false), m(wB, diag: false), m(wB, diag: true)
        ]
        let rgbBias = Int32(((127.5 * (1.0 - con) + bri * 255.0) * 1000.0).rounded())
        var postBias: [Int32] = [0, rgbBias, rgbBias, rgbBias]

        vImageMatrixMultiply_ARGB8888(&bufA, &bufB, &matrix, 1000, nil, &postBias, vImage_Flags(kvImageNoFlags))

        guard let outCtx = CGContext(
            data: dataB,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ), let result = outCtx.makeImage() else {
            return nil
        }

        lock.lock()
        if cacheOrder.count >= maxEntries, let oldest = cacheOrder.first {
            cacheOrder.removeFirst()
            cache.removeValue(forKey: oldest)
        }
        cache[key] = result
        cacheOrder.append(key)
        lock.unlock()
        return result
    }
}
