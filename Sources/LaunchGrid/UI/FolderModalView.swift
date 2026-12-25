import AppKit
import QuartzCore

private final class FlippedDocumentView: NSView {
    override var isFlipped: Bool { true }
}

final class FolderModalView: NSView, NSTextFieldDelegate {
    var onLaunchApp: ((AppItem) -> Void)?
    var onRenameFolder: ((String, String) -> Void)?
    var onRemoveAppFromFolder: ((String, String) -> Void)?
    var onClose: (() -> Void)?

    private let folder: FolderItem
    private let apps: [AppItem]

    private let dimView = NSView()
    private let titleField = NSTextField()
    private var glassPanel: NSView!
    private let scrollView = NSScrollView()
    private let innerGrid = FlippedDocumentView()

    private var draggedApp: AppItem?
    private var dragGhost: NSImageView?
    private var dragOffset: NSPoint = .zero

    init(frame: NSRect, folder: FolderItem, apps: [AppItem]) {
        self.folder = folder
        self.apps = apps
        super.init(frame: frame)
        setup()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setup() {
        wantsLayer = true
        appearance = NSAppearance(named: .darkAqua)

        dimView.wantsLayer = true
        dimView.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.38).cgColor
        dimView.frame = bounds
        dimView.autoresizingMask = [.width, .height]
        addSubview(dimView)

        let panelW = min(760, max(500, bounds.width * 0.60))
        let cols = 5
        let rowsCount = max(2, (apps.count + cols - 1) / cols)
        let cellH: CGFloat = 136
        let visibleRows = min(rowsCount, 4)
        let padY: CGFloat = 22
        let panelH = min(bounds.height * 0.68, CGFloat(visibleRows) * cellH + padY * 2)

        titleField.stringValue = folder.name
        titleField.isBordered = false
        titleField.drawsBackground = false
        titleField.alignment = .center
        titleField.font = NSFont.systemFont(ofSize: 28, weight: .semibold)
        titleField.textColor = .white
        titleField.focusRingType = .none
        titleField.delegate = self
        let titleShadow = NSShadow()
        titleShadow.shadowColor = NSColor.black.withAlphaComponent(0.55)
        titleShadow.shadowOffset = NSSize(width: 0, height: -1)
        titleShadow.shadowBlurRadius = 4
        titleField.shadow = titleShadow
        titleField.frame = NSRect(
            x: (bounds.width - panelW) * 0.5,
            y: (bounds.height + panelH) * 0.5 + 16,
            width: panelW,
            height: 40
        )
        addSubview(titleField)

        let contentH = max(panelH, CGFloat(rowsCount) * cellH + padY * 2)
        innerGrid.frame = NSRect(x: 0, y: 0, width: panelW, height: contentH)
        let padX: CGFloat = 24
        let cellW = (panelW - padX * 2) / CGFloat(cols)
        let modalIconSize: CGFloat = 88

        for (idx, app) in apps.enumerated() {
            let col = idx % cols
            let row = idx / cols
            let tileW = min(132, cellW - 4)
            let tileH: CGFloat = 128
            let x = padX + CGFloat(col) * cellW + (cellW - tileW) * 0.5
            let y = padY + CGFloat(row) * cellH + (cellH - tileH) * 0.5
            let tile = AppTileView(
                frame: NSRect(x: x, y: y, width: tileW, height: tileH),
                content: .app(app),
                pageIndex: 0,
                entryIndex: idx,
                iconSize: modalIconSize
            )
            tile.onActivate = { [weak self] _ in
                self?.onLaunchApp?(app)
            }
            tile.onDragBegan = { [weak self] t, ev in
                self?.beginDragOut(app: app, tile: t, event: ev)
            }
            tile.onDragMoved = { [weak self] ev in
                self?.moveDragOut(event: ev)
            }
            tile.onDragEnded = { [weak self] ev in
                self?.endDragOut(event: ev)
            }
            innerGrid.addSubview(tile)
        }

        scrollView.frame = NSRect(x: 0, y: 0, width: panelW, height: panelH)
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = (rowsCount > 4)
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.documentView = innerGrid

        glassPanel = GlassFactory.makeGlassView(
            style: .regular,
            cornerRadius: 32,
            tint: NSColor.white.withAlphaComponent(0.10),
            interactive: false,
            content: scrollView
        )
        glassPanel.appearance = NSAppearance(named: .darkAqua)
        glassPanel.frame = NSRect(
            x: (bounds.width - panelW) * 0.5,
            y: (bounds.height - panelH) * 0.5,
            width: panelW,
            height: panelH
        )
        addSubview(glassPanel)

        animateIn()
    }

    private func animateIn() {
        glassPanel.alphaValue = 0
        titleField.alphaValue = 0
        dimView.alphaValue = 0
        if let layer = glassPanel.layer {
            layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            layer.position = CGPoint(x: glassPanel.frame.midX, y: glassPanel.frame.midY)
            let spring = CASpringAnimation(keyPath: "transform.scale")
            spring.fromValue = 0.88
            spring.toValue = 1.0
            spring.damping = 20
            spring.stiffness = 320
            spring.duration = spring.settlingDuration
            layer.add(spring, forKey: "modalPop")
        }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.16
            glassPanel.animator().alphaValue = 1
            titleField.animator().alphaValue = 1
            dimView.animator().alphaValue = 1
        }
    }

    func commitRenameIfNeeded() {
        let updated = titleField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if !updated.isEmpty && updated != folder.name {
            onRenameFolder?(folder.id, updated)
        }
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        commitRenameIfNeeded()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            commitRenameIfNeeded()
            window?.makeFirstResponder(nil)
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            onClose?()
            return true
        }
        return false
    }

    // Absorb scroll events while folder modal is open so background pages never swipe accidentally
    override func scrollWheel(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        if glassPanel.frame.contains(pt) {
            scrollView.scrollWheel(with: event)
        }
    }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        if !glassPanel.frame.contains(pt) && !titleField.frame.contains(pt) {
            commitRenameIfNeeded()
            onClose?()
        }
    }

    private func beginDragOut(app: AppItem, tile: AppTileView, event: NSEvent) {
        draggedApp = app
        let loc = convert(event.locationInWindow, from: nil)
        let origin = convert(tile.frame.origin, from: tile.superview)
        dragOffset = NSPoint(x: loc.x - origin.x, y: loc.y - origin.y)
        if let snap = tile.makeDragSnapshot() {
            let ghost = NSImageView(frame: NSRect(origin: origin, size: tile.frame.size))
            ghost.image = snap
            ghost.alphaValue = 0.9
            addSubview(ghost)
            dragGhost = ghost
        }
    }

    private func moveDragOut(event: NSEvent) {
        guard let ghost = dragGhost else { return }
        let loc = convert(event.locationInWindow, from: nil)
        ghost.frame.origin = NSPoint(x: loc.x - dragOffset.x, y: loc.y - dragOffset.y)
    }

    private func endDragOut(event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        dragGhost?.removeFromSuperview()
        dragGhost = nil
        guard let app = draggedApp else { return }
        draggedApp = nil

        if !glassPanel.frame.contains(loc) {
            commitRenameIfNeeded()
            onRemoveAppFromFolder?(app.id, folder.id)
        }
    }
}
