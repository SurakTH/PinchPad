import AppKit
import CoreImage
import ImageIO

enum WallpaperBackdropService {
    private static var cache: [String: CGImage] = [:]
    private static var cacheOrder: [String] = []
    private static let maxEntries = 4

    static func blurredWallpaper(for screen: NSScreen) -> CGImage? {
        guard let url = NSWorkspace.shared.desktopImageURL(for: screen) else {
            return nil
        }

        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue else {
            return nil
        }

        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let mtime = (attrs?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let key = "\(url.path)|\(Int64(mtime))"

        if let cached = cache[key] {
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

        let ciInput = CIImage(cgImage: thumb)
        let extent = ciInput.extent

        let clamped = ciInput.clampedToExtent()
        guard let blur = CIFilter(name: "CIGaussianBlur") else { return nil }
        blur.setValue(clamped, forKey: kCIInputImageKey)
        blur.setValue(22.0, forKey: kCIInputRadiusKey)

        guard let blurred = blur.outputImage else { return nil }

        let tuned: CIImage
        if let color = CIFilter(name: "CIColorControls") {
            color.setValue(blurred, forKey: kCIInputImageKey)
            color.setValue(1.15, forKey: kCIInputSaturationKey)
            color.setValue(-0.05, forKey: kCIInputBrightnessKey)
            color.setValue(1.03, forKey: kCIInputContrastKey)
            tuned = color.outputImage ?? blurred
        } else {
            tuned = blurred
        }

        let cropped = tuned.cropped(to: extent)
        let context = CIContext(options: [.useSoftwareRenderer: false])
        guard let result = context.createCGImage(cropped, from: extent) else {
            return nil
        }

        if cacheOrder.count >= maxEntries, let oldest = cacheOrder.first {
            cacheOrder.removeFirst()
            cache.removeValue(forKey: oldest)
        }
        cache[key] = result
        cacheOrder.append(key)
        return result
    }
}
