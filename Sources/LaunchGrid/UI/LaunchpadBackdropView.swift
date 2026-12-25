import AppKit

final class LaunchpadBackdropView: NSView {
    var onBackgroundClick: (() -> Void)?

    private let visualEffectView = NSVisualEffectView()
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

        visualEffectView.material = .fullScreenUI
        visualEffectView.blendingMode = .behindWindow
        visualEffectView.state = .active
        visualEffectView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(visualEffectView)

        NSLayoutConstraint.activate([
            visualEffectView.leadingAnchor.constraint(equalTo: leadingAnchor),
            visualEffectView.trailingAnchor.constraint(equalTo: trailingAnchor),
            visualEffectView.topAnchor.constraint(equalTo: topAnchor),
            visualEffectView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])

        // Subtle adaptive scrim so white San Francisco labels stay crisp over bright wallpapers
        scrimLayer.backgroundColor = NSColor.black.withAlphaComponent(0.22).cgColor
        layer?.addSublayer(scrimLayer)
    }

    override func layout() {
        super.layout()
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
