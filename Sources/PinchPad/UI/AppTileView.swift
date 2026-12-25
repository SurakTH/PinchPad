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
            animateScale(isDropTargetHighlighted ? 1.07 : 1.0)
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
        selectionPill.translatesAutoresizingMaskIntoConstraints = false
        addSubview(selectionPill)

        iconContainer.wantsLayer = true
        iconContainer.translatesAutoresizingMaskIntoConstraints = false
        addSubview(iconContainer)

        let ringSize = iconSize + 14
        dropHighlightRing.wantsLayer = true
        dropHighlightRing.layer?.cornerRadius = ringSize * 0.23
        dropHighlightRing.layer?.borderWidth = 2.5
        dropHighlightRing.layer?.borderColor = NSColor.white.withAlphaComponent(0.88).cgColor
        dropHighlightRing.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.12).cgColor
        dropHighlightRing.isHidden = true
        dropHighlightRing.translatesAutoresizingMaskIntoConstraints = false
        addSubview(dropHighlightRing)

        titleLabel.alignment = .center
        titleLabel.font = NSFont.systemFont(ofSize: 13, weight: .regular)
        titleLabel.textColor = NSColor.white.withAlphaComponent(0.96)
        titleLabel.maximumNumberOfLines = 1
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.65)
        shadow.shadowOffset = NSSize(width: 0, height: -1)
        shadow.shadowBlurRadius = 3
        titleLabel.shadow = shadow
        addSubview(titleLabel)

        NSLayoutConstraint.activate([
            selectionPill.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            selectionPill.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            selectionPill.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            selectionPill.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),

            iconContainer.centerXAnchor.constraint(equalTo: centerXAnchor),
            iconContainer.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            iconContainer.widthAnchor.constraint(equalToConstant: iconSize),
            iconContainer.heightAnchor.constraint(equalToConstant: iconSize),

            dropHighlightRing.centerXAnchor.constraint(equalTo: iconContainer.centerXAnchor),
            dropHighlightRing.centerYAnchor.constraint(equalTo: iconContainer.centerYAnchor),
            dropHighlightRing.widthAnchor.constraint(equalToConstant: ringSize),
            dropHighlightRing.heightAnchor.constraint(equalToConstant: ringSize),

            titleLabel.topAnchor.constraint(equalTo: iconContainer.bottomAnchor, constant: 5),
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4)
        ])

        configureContent()
    }

    private func configureContent() {
        switch content {
        case .app(let app):
            titleLabel.stringValue = app.name
            iconImageView.imageScaling = .scaleProportionallyUpOrDown
            iconImageView.translatesAutoresizingMaskIntoConstraints = false
            iconContainer.addSubview(iconImageView)
            NSLayoutConstraint.activate([
                iconImageView.leadingAnchor.constraint(equalTo: iconContainer.leadingAnchor),
                iconImageView.trailingAnchor.constraint(equalTo: iconContainer.trailingAnchor),
                iconImageView.topAnchor.constraint(equalTo: iconContainer.topAnchor),
                iconImageView.bottomAnchor.constraint(equalTo: iconContainer.bottomAnchor)
            ])
            IconCache.shared.icon(for: app) { [weak self] img in
                self?.iconImageView.image = img
            }

        case .folder(let folder, let apps):
            titleLabel.stringValue = folder.name
            let corner = floor(iconSize * 0.225)
            let squircle = NSVisualEffectView()
            squircle.appearance = NSAppearance(named: .darkAqua)
            squircle.material = .hudWindow
            squircle.blendingMode = .withinWindow
            squircle.state = .active
            squircle.wantsLayer = true
            squircle.layer?.cornerRadius = corner
            squircle.layer?.masksToBounds = true
            squircle.layer?.borderWidth = 0.5
            squircle.layer?.borderColor = NSColor.white.withAlphaComponent(0.24).cgColor
            squircle.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.10).cgColor
            squircle.translatesAutoresizingMaskIntoConstraints = false

            let miniGrid = FolderMiniGridView(apps: apps)
            miniGrid.translatesAutoresizingMaskIntoConstraints = false
            squircle.addSubview(miniGrid)
            iconContainer.addSubview(squircle)

            NSLayoutConstraint.activate([
                squircle.leadingAnchor.constraint(equalTo: iconContainer.leadingAnchor),
                squircle.trailingAnchor.constraint(equalTo: iconContainer.trailingAnchor),
                squircle.topAnchor.constraint(equalTo: iconContainer.topAnchor),
                squircle.bottomAnchor.constraint(equalTo: iconContainer.bottomAnchor),

                miniGrid.leadingAnchor.constraint(equalTo: squircle.leadingAnchor),
                miniGrid.trailingAnchor.constraint(equalTo: squircle.trailingAnchor),
                miniGrid.topAnchor.constraint(equalTo: squircle.topAnchor),
                miniGrid.bottomAnchor.constraint(equalTo: squircle.bottomAnchor)
            ])
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        animateScale(1.05)
    }

    override func mouseExited(with event: NSEvent) {
        animateScale(1.0)
    }

    private func animateScale(_ scale: CGFloat) {
        guard let layer = iconContainer.layer else { return }
        layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        layer.position = CGPoint(x: iconContainer.frame.midX, y: iconContainer.frame.midY)
        let spring = CASpringAnimation(keyPath: "transform.scale")
        spring.fromValue = layer.presentation()?.value(forKeyPath: "transform.scale") ?? 1.0
        spring.toValue = scale
        spring.damping = 18
        spring.stiffness = 320
        spring.mass = 0.8
        spring.duration = spring.settlingDuration
        layer.transform = CATransform3DMakeScale(scale, scale, 1.0)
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
