import AppKit

final class LaunchpadBackdropView: NSView {
    var onBackgroundClick: (() -> Void)?

    private let wallpaperLayer = CALayer()
    private let fallbackBlurView = NSVisualEffectView()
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

        fallbackBlurView.appearance = NSAppearance(named: .darkAqua)
        fallbackBlurView.material = .hudWindow
        fallbackBlurView.blendingMode = .behindWindow
        fallbackBlurView.state = .active
        fallbackBlurView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(fallbackBlurView)

        NSLayoutConstraint.activate([
            fallbackBlurView.leadingAnchor.constraint(equalTo: leadingAnchor),
            fallbackBlurView.trailingAnchor.constraint(equalTo: trailingAnchor),
            fallbackBlurView.topAnchor.constraint(equalTo: topAnchor),
            fallbackBlurView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])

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
            fallbackBlurView.isHidden = true
            scrimLayer.backgroundColor = NSColor.black.withAlphaComponent(0.28).cgColor
        } else {
            wallpaperLayer.contents = nil
            wallpaperLayer.isHidden = true
            fallbackBlurView.isHidden = false
            scrimLayer.backgroundColor = NSColor.black.withAlphaComponent(0.32).cgColor
        }
    }

    func clearWallpaper() {
        wallpaperLayer.contents = nil
    }

    override func layout() {
        super.layout()
        wallpaperLayer.frame = bounds
        scrimLayer.frame = bounds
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
