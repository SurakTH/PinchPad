import AppKit
import QuartzCore

private final class FolderMiniGridView: NSView {
    private var miniViews: [NSImageView] = []

    init(apps: [AppItem]) {
        super.init(frame: .zero)
        wantsLayer = true
        for app in apps.prefix(9) {
            let miniView = NSImageView()
            miniView.imageScaling = .scaleProportionallyUpOrDown
            if let cached = IconCache.shared.cachedMiniIcon(for: app) {
                miniView.image = cached
            } else {
                IconCache.shared.icon(for: app) { img in
                    miniView.image = img
                }
            }
            addSubview(miniView)
            miniViews.append(miniView)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        let s = min(bounds.width, bounds.height)
        guard s > 8 else { return }
        let pad = max(8, floor(s * 0.115))
        let gap = max(3, floor(s * 0.045))
        let cellSize = (s - pad * 2 - gap * 2) / 3.0
        for (idx, miniView) in miniViews.enumerated() {
            let col = idx % 3
            let row = idx / 3
            let x = pad + CGFloat(col) * (cellSize + gap)
            let y = s - pad - CGFloat(row + 1) * cellSize - CGFloat(row) * gap
            miniView.frame = NSRect(x: x, y: y, width: cellSize, height: cellSize)
        }
    }
}

final class AppTileView: NSView {
    enum Content {
        case app(AppItem)
        case folder(FolderItem, [AppItem])
    }

    let content: Content
    let pageIndex: Int
    let entryIndex: Int
    let iconSize: CGFloat

    var onActivate: ((AppTileView) -> Void)?
    var onContextAction: ((ContextAction, AppTileView) -> Void)?
    var onDragBegan: ((AppTileView, NSEvent) -> Void)?
    var onDragMoved: ((NSEvent) -> Void)?
    var onDragEnded: ((NSEvent) -> Void)?
    var isHoverEnabled: (() -> Bool)?

    enum ContextAction {
        case open
        case showInFinder
        case hideApp
        case renameFolder
    }

    private let selectionPill = NSView()
    private let iconContainer = NSView()
    private let iconImageView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let dropHighlightRing = NSView()

    private var squircleView: NSView?

    private var mouseDownEvent: NSEvent?
    private var isDragging = false
    private var trackingArea: NSTrackingArea?

    var iconCenterPoint: NSPoint {
        NSPoint(x: iconContainer.frame.midX, y: iconContainer.frame.midY)
    }

    var isSelected: Bool = false {
        didSet {
            selectionPill.isHidden = !isSelected
        }
    }

    var isDropTargetHighlighted: Bool = false {
        didSet {
            dropHighlightRing.isHidden = !isDropTargetHighlighted
            animateScale(isDropTargetHighlighted ? 1.08 : 1.0)
        }
    }

    init(frame: NSRect, content: Content, pageIndex: Int, entryIndex: Int, iconSize: CGFloat = 96) {
        self.content = content
        self.pageIndex = pageIndex
        self.entryIndex = entryIndex
        self.iconSize = iconSize
        super.init(frame: frame)
        setup()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setup() {
        wantsLayer = true
        appearance = NSAppearance(named: .darkAqua)

        selectionPill.wantsLayer = true
        selectionPill.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.16).cgColor
        selectionPill.layer?.cornerRadius = 18
        selectionPill.layer?.borderWidth = 0.5
        selectionPill.layer?.borderColor = NSColor.white.withAlphaComponent(0.28).cgColor
        selectionPill.isHidden = true
        addSubview(selectionPill)

        iconContainer.wantsLayer = true
        iconContainer.autoresizesSubviews = true
        addSubview(iconContainer)

        let ringSize = iconSize + 14
        dropHighlightRing.wantsLayer = true
        dropHighlightRing.layer?.cornerRadius = ringSize * 0.23
        dropHighlightRing.layer?.borderWidth = 2.5
        dropHighlightRing.layer?.borderColor = NSColor.white.withAlphaComponent(0.88).cgColor
        dropHighlightRing.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.12).cgColor
        dropHighlightRing.isHidden = true
        addSubview(dropHighlightRing)

        titleLabel.alignment = .center
        titleLabel.font = NSFont.systemFont(ofSize: 13, weight: .regular)
        titleLabel.textColor = NSColor.white.withAlphaComponent(0.96)
        titleLabel.maximumNumberOfLines = 1
        titleLabel.lineBreakMode = .byTruncatingTail
        addSubview(titleLabel)

        configureContent()
        layoutTileSubviews()
    }

    override func layout() {
        super.layout()
        layoutTileSubviews()
    }

    private func layoutTileSubviews() {
        let w = bounds.width
        let h = bounds.height
        guard w > 0, h > 0 else { return }

        selectionPill.frame = NSRect(x: 4, y: 2, width: max(0, w - 8), height: max(0, h - 4))

        let iconX = floor((w - iconSize) * 0.5)
        let iconY = h - 2 - iconSize
        iconContainer.frame = NSRect(x: iconX, y: iconY, width: iconSize, height: iconSize)

        let ringSize = iconSize + 14
        dropHighlightRing.frame = NSRect(
            x: floor((w - ringSize) * 0.5),
            y: iconY - 7,
            width: ringSize,
            height: ringSize
        )

        let labelHeight: CGFloat = 17
        titleLabel.frame = NSRect(
            x: 4,
            y: iconY - 5 - labelHeight,
            width: max(0, w - 8),
            height: labelHeight
        )
    }

    private static let titleShadow: NSShadow = {
        let s = NSShadow()
        s.shadowColor = NSColor.black.withAlphaComponent(0.72)
        s.shadowOffset = NSSize(width: 0, height: -1)
        s.shadowBlurRadius = 2.5
        return s
    }()

    private static let titleParagraphStyle: NSParagraphStyle = {
        let p = NSMutableParagraphStyle()
        p.alignment = .center
        p.lineBreakMode = .byTruncatingTail
        return p
    }()

    private static let titleAttributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 13, weight: .regular),
        .foregroundColor: NSColor.white.withAlphaComponent(0.96),
        .shadow: titleShadow,
        .paragraphStyle: titleParagraphStyle
    ]

    private func setTitle(_ text: String) {
        titleLabel.attributedStringValue = NSAttributedString(string: text, attributes: Self.titleAttributes)
    }

    private func configureContent() {
        switch content {
        case .app(let app):
            setTitle(app.name)
            iconImageView.imageScaling = .scaleProportionallyUpOrDown
            iconImageView.autoresizingMask = [.width, .height]
            iconImageView.frame = iconContainer.bounds
            iconContainer.addSubview(iconImageView)
            if let cached = IconCache.shared.cachedIcon(for: app) {
                iconImageView.image = cached
            } else {
                IconCache.shared.icon(for: app) { [weak self] img in
                    self?.iconImageView.image = img
                }
            }

        case .folder(let folder, let apps):
            setTitle(folder.name)
            let corner = floor(iconSize * 0.225)
            let squircle = NSView(frame: iconContainer.bounds)
            squircle.wantsLayer = true
            squircle.layer?.cornerRadius = corner
            squircle.layer?.cornerCurve = .continuous
            squircle.layer?.masksToBounds = true
            squircle.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.16).cgColor
            squircle.layer?.borderWidth = 0.75
            squircle.layer?.borderColor = NSColor.white.withAlphaComponent(0.28).cgColor
            squircle.autoresizingMask = [.width, .height]
            squircle.autoresizesSubviews = true

            let miniGrid = FolderMiniGridView(apps: apps)
            miniGrid.frame = squircle.bounds
            miniGrid.autoresizingMask = [.width, .height]
            squircle.addSubview(miniGrid)
            iconContainer.addSubview(squircle)
            squircleView = squircle
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeInKeyWindow],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        guard !isDragging, (isHoverEnabled?() ?? true) else { return }
        animateScale(1.05)
    }

    override func mouseExited(with event: NSEvent) {
        animateScale(1.0)
    }

    private func animateScale(_ scale: CGFloat) {
        guard let layer = iconContainer.layer else { return }
        let cx = iconContainer.bounds.midX
        let cy = iconContainer.bounds.midY
        var targetTransform = CATransform3DIdentity
        if abs(scale - 1.0) > 0.0001 {
            targetTransform = CATransform3DTranslate(targetTransform, cx, cy, 0)
            targetTransform = CATransform3DScale(targetTransform, scale, scale, 1.0)
            targetTransform = CATransform3DTranslate(targetTransform, -cx, -cy, 0)
        }
        let currentTransform = layer.presentation()?.transform ?? layer.transform
        let spring = CASpringAnimation(keyPath: "transform")
        spring.fromValue = NSValue(caTransform3D: currentTransform)
        spring.toValue = NSValue(caTransform3D: targetTransform)
        spring.damping = 18
        spring.stiffness = 320
        spring.mass = 0.8
        spring.duration = spring.settlingDuration
        layer.transform = targetTransform
        layer.add(spring, forKey: "hoverScale")
    }

    func makeDragSnapshot() -> NSImage? {
        guard let rep = bitmapImageRepForCachingDisplay(in: bounds) else { return nil }
        cacheDisplay(in: bounds, to: rep)
        let img = NSImage(size: bounds.size)
        img.addRepresentation(rep)
        return img
    }

    override func mouseDown(with event: NSEvent) {
        mouseDownEvent = event
        isDragging = false
        animateScale(0.94)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let down = mouseDownEvent else { return }
        let dist = hypot(
            event.locationInWindow.x - down.locationInWindow.x,
            event.locationInWindow.y - down.locationInWindow.y
        )
        if !isDragging && dist > 6 {
            isDragging = true
            onDragBegan?(self, event)
            alphaValue = 0.0
        } else if isDragging {
            onDragMoved?(event)
        }
    }

    override func mouseUp(with event: NSEvent) {
        animateScale(1.0)
        if isDragging {
            isDragging = false
            alphaValue = 1.0
            onDragEnded?(event)
        } else if mouseDownEvent != nil {
            let pt = convert(event.locationInWindow, from: nil)
            if bounds.contains(pt) {
                onActivate?(self)
            }
        }
        mouseDownEvent = nil
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        switch content {
        case .app:
            let openItem = NSMenuItem(title: "Open", action: #selector(ctxOpen), keyEquivalent: "")
            openItem.target = self
            openItem.image = NSImage(systemSymbolName: "arrow.up.forward.app", accessibilityDescription: nil)
            menu.addItem(openItem)

            let finderItem = NSMenuItem(title: "Show in Finder", action: #selector(ctxFinder), keyEquivalent: "")
            finderItem.target = self
            finderItem.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)
            menu.addItem(finderItem)

            menu.addItem(.separator())

            let hideItem = NSMenuItem(title: "Hide from PinchPad", action: #selector(ctxHide), keyEquivalent: "")
            hideItem.target = self
            hideItem.image = NSImage(systemSymbolName: "eye.slash", accessibilityDescription: nil)
            menu.addItem(hideItem)

        case .folder:
            let openItem = NSMenuItem(title: "Open Folder", action: #selector(ctxOpen), keyEquivalent: "")
            openItem.target = self
            openItem.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)
            menu.addItem(openItem)

            let renameItem = NSMenuItem(title: "Rename Folder", action: #selector(ctxRename), keyEquivalent: "")
            renameItem.target = self
            renameItem.image = NSImage(systemSymbolName: "pencil", accessibilityDescription: nil)
            menu.addItem(renameItem)
        }
        return menu
    }

    @objc private func ctxOpen() { onContextAction?(.open, self) }
    @objc private func ctxFinder() { onContextAction?(.showInFinder, self) }
    @objc private func ctxHide() { onContextAction?(.hideApp, self) }
    @objc private func ctxRename() { onContextAction?(.renameFolder, self) }
}
