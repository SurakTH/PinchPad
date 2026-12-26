import AppKit

final class LaunchpadBackdropView: NSView {
    var onBackgroundClick: (() -> Void)?

    private let wallpaperLayer = CALayer()
    private var fallbackBlurView: NSVisualEffectView?
    private let scrimLayer = CALayer()
    private var mouseDownPoint: NSPoint?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setup() {
        wantsLayer = true
        appearance = NSAppearance(named: .darkAqua)

        wallpaperLayer.contentsGravity = .resizeAspectFill
        wallpaperLayer.masksToBounds = true
        wallpaperLayer.isHidden = true
        layer?.addSublayer(wallpaperLayer)

        scrimLayer.backgroundColor = NSColor.black.withAlphaComponent(0.28).cgColor
        layer?.addSublayer(scrimLayer)
    }

    func configure(for screen: NSScreen) {
        if let cgImage = WallpaperBackdropService.blurredWallpaper(for: screen) {
            wallpaperLayer.contents = cgImage
            wallpaperLayer.isHidden = false
            fallbackBlurView?.removeFromSuperview()
            fallbackBlurView = nil
            scrimLayer.backgroundColor = NSColor.black.withAlphaComponent(0.28).cgColor
        } else {
            wallpaperLayer.contents = nil
            wallpaperLayer.isHidden = true
            if fallbackBlurView == nil {
                let blur = NSVisualEffectView(frame: bounds)
                blur.appearance = NSAppearance(named: .darkAqua)
                blur.material = .hudWindow
                blur.blendingMode = .behindWindow
                blur.state = .active
                blur.autoresizingMask = [.width, .height]
                addSubview(blur, positioned: .below, relativeTo: nil)
                fallbackBlurView = blur
            }
            scrimLayer.backgroundColor = NSColor.black.withAlphaComponent(0.32).cgColor
        }
    }

    func clearWallpaper() {
        wallpaperLayer.contents = nil
        fallbackBlurView?.removeFromSuperview()
        fallbackBlurView = nil
    }

    override func layout() {
        super.layout()
        wallpaperLayer.frame = bounds
        scrimLayer.frame = bounds
        fallbackBlurView?.frame = bounds
    }

    override func mouseDown(with event: NSEvent) {
        mouseDownPoint = convert(event.locationInWindow, from: nil)
    }

    override func mouseUp(with event: NSEvent) {
        guard let down = mouseDownPoint else { return }
        mouseDownPoint = nil
        let up = convert(event.locationInWindow, from: nil)
        let dist = hypot(up.x - down.x, up.y - down.y)
        if dist < 6 {
            onBackgroundClick?()
        }
    }
}
