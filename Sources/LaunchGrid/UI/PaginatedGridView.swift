import AppKit
import QuartzCore

final class PaginatedGridView: NSView {
    var onLaunchApp: ((AppItem) -> Void)?
    var onOpenFolder: ((FolderItem, AppTileView) -> Void)?
    var onPageChanged: ((Int, Int) -> Void)?
    var onShowInFinder: ((AppItem) -> Void)?
    var onHideApp: ((AppItem) -> Void)?
    var onLayoutMutated: (() -> Void)?
    var onBackgroundClick: (() -> Void)?

    private let layoutStore: LayoutStore
    private var appMap: [String: AppItem] = [:]
    private var columns: Int = 7
    private var rows: Int = 5
    private var iconScale: CGFloat = 1.0
    private var lastApps: [AppItem] = []
    private var lastSearchQuery: String = ""
    private var lastBuiltIconSize: CGFloat = 0

    private let pagesContainer = NSView()
    private var glassBatchHost: NSView!
    private var pageViews: [NSView] = []
    private var tileViews: [AppTileView] = []

    private(set) var currentPage: Int = 0
    private(set) var searchResults: [AppItem]?
    private var selectedIndex: Int?

    // 2-finger swipe state
    private var swipeOffsetX: CGFloat = 0
    private var isSwiping = false

    // Drag & Drop state
    private var draggedTile: AppTileView?
    private var dragGhostView: NSImageView?
    private var dragOffsetInTile: NSPoint = .zero
    private var highlightedTargetTile: AppTileView?
    private var edgeTurnTimer: Timer?
    private var lastEdgeDirection: Int = 0

    // Background click
    private var bgMouseDownPoint: NSPoint?

    init(frame: NSRect, layoutStore: LayoutStore) {
        self.layoutStore = layoutStore
        super.init(frame: frame)
        setup()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setup() {
        wantsLayer = true
        appearance = NSAppearance(named: .darkAqua)
        pagesContainer.wantsLayer = true
        pagesContainer.frame = bounds
        pagesContainer.autoresizingMask = [.width, .height]

        glassBatchHost = GlassFactory.makeGlassContainer(spacing: 18, content: pagesContainer)
        glassBatchHost.frame = bounds
        glassBatchHost.autoresizingMask = [.width, .height]
        addSubview(glassBatchHost)
    }

    func reload(apps: [AppItem], columns: Int, rows: Int, iconScale: CGFloat, searchQuery: String) {
        self.lastApps = apps
        self.columns = max(4, columns)
        self.rows = max(3, rows)
        self.iconScale = max(0.75, min(1.30, iconScale))
        self.lastSearchQuery = searchQuery
        self.appMap = Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0) })

        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            searchResults = nil
        } else {
            searchResults = fuzzyFilter(apps: apps, query: trimmed)
            currentPage = 0
        }

        selectedIndex = searchResults?.isEmpty == false ? 0 : nil
        rebuildPages()
    }

    private func fuzzyFilter(apps: [AppItem], query: String) -> [AppItem] {
        let q = query.lowercased()
        let hidden = layoutStore.state.hiddenAppIDs
        let visible = apps.filter { !hidden.contains($0.id) }

        var scored: [(app: AppItem, score: Int)] = []
        for app in visible {
            let name = app.name.lowercased()
            if name == q {
                scored.append((app, 1000))
            } else if name.hasPrefix(q) {
                scored.append((app, 800 - name.count))
            } else if let range = name.range(of: q) {
                let offset = name.distance(from: name.startIndex, to: range.lowerBound)
                scored.append((app, 500 - offset * 5 - name.count))
            } else if isSubsequence(q, in: name) {
                scored.append((app, 200 - name.count))
            }
        }

        scored.sort { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.app.name.localizedCaseInsensitiveCompare(rhs.app.name) == .orderedAscending
        }
        return scored.map(\.app)
    }

    private func isSubsequence(_ needle: String, in haystack: String) -> Bool {
        var it = haystack.makeIterator()
        for ch in needle {
            var matched = false
            while let h = it.next() {
                if h == ch {
                    matched = true
                    break
                }
            }
            if !matched { return false }
        }
        return true
    }

    var totalPages: Int {
        if let results = searchResults {
            let cap = max(1, columns * rows)
            return max(1, (results.count + cap - 1) / cap)
        }
        return max(1, layoutStore.state.pages.count)
    }

    override func layout() {
        super.layout()
        glassBatchHost.frame = bounds
        if bounds.width > 100 && bounds.height > 100 && !lastApps.isEmpty {
            let m = gridMetrics()
            if abs(m.iconSize - lastBuiltIconSize) >= 2 {
                rebuildPages()
                return
            }
        }
        layoutPageViews(animated: false)
    }

    private func computeIconSize(cellW: CGFloat, cellH: CGFloat) -> CGFloat {
        let base = floor(min(cellW * 0.68, cellH * 0.74))
        let scaled = floor(base * iconScale)
        return max(76, min(136, scaled))
    }

    private func gridMetrics() -> (originX: CGFloat, originY: CGFloat, cellW: CGFloat, cellH: CGFloat, iconSize: CGFloat) {
        let w = bounds.width
        let h = bounds.height
        let horizontalInset = max(48, w * 0.068)
        let topInset: CGFloat = 4
        let bottomInset: CGFloat = 4
        let usableW = max(200, w - horizontalInset * 2)
        let usableH = max(200, h - topInset - bottomInset)

        let cellW = usableW / CGFloat(columns)
        let cellH = usableH / CGFloat(rows)
        let iconSize = computeIconSize(cellW: cellW, cellH: cellH)
        return (horizontalInset, h - topInset, cellW, cellH, iconSize)
    }

    private func frameForSlot(index: Int, metrics m: (originX: CGFloat, originY: CGFloat, cellW: CGFloat, cellH: CGFloat, iconSize: CGFloat)) -> NSRect {
        let col = index % columns
        let row = index / columns
        let tileW = min(m.cellW - 4, m.iconSize + 44)
        let tileH = min(m.cellH, m.iconSize + 28)
        let x = m.originX + CGFloat(col) * m.cellW + (m.cellW - tileW) * 0.5
        let y = m.originY - CGFloat(row + 1) * m.cellH + (m.cellH - tileH) * 0.5
        return NSRect(x: x, y: y, width: tileW, height: tileH)
    }

    private func rebuildPages() {
        pageViews.forEach { $0.removeFromSuperview() }
        pageViews.removeAll()
        tileViews.removeAll()

        let pageCount = totalPages
        currentPage = max(0, min(currentPage, pageCount - 1))

        let cap = max(1, columns * rows)
        let m = gridMetrics()
        lastBuiltIconSize = m.iconSize

        for pIdx in 0..<pageCount {
            let pageView = NSView(frame: bounds)
            pageView.wantsLayer = true
            pagesContainer.addSubview(pageView)
            pageViews.append(pageView)

            if let results = searchResults {
                let start = pIdx * cap
                let end = min(start + cap, results.count)
                if start < end {
                    let slice = results[start..<end]
                    for (eIdx, app) in slice.enumerated() {
                        let tile = makeTile(content: .app(app), pageIndex: pIdx, entryIndex: eIdx, iconSize: m.iconSize)
                        tile.isSelected = (pIdx == 0 && eIdx == selectedIndex)
                        pageView.addSubview(tile)
                        tileViews.append(tile)
                    }
                }
            } else {
                guard pIdx < layoutStore.state.pages.count else { continue }
                let entries = layoutStore.state.pages[pIdx].entries
                for (eIdx, entry) in entries.enumerated() {
                    let content: AppTileView.Content?
                    switch entry {
                    case .app(let appID):
                        if let app = appMap[appID] {
                            content = .app(app)
                        } else {
                            content = nil
                        }
                    case .folder(let folder):
                        let folderApps = folder.appIDs.compactMap { appMap[$0] }
                        content = .folder(folder, folderApps)
                    }
                    guard let content else { continue }
                    let tile = makeTile(content: content, pageIndex: pIdx, entryIndex: eIdx, iconSize: m.iconSize)
                    pageView.addSubview(tile)
                    tileViews.append(tile)
                }
            }
        }

        layoutPageViews(animated: false)
        onPageChanged?(currentPage, pageCount)
    }

    private func makeTile(content: AppTileView.Content, pageIndex: Int, entryIndex: Int, iconSize: CGFloat) -> AppTileView {
        let tile = AppTileView(frame: .zero, content: content, pageIndex: pageIndex, entryIndex: entryIndex, iconSize: iconSize)
        tile.onActivate = { [weak self] t in
            self?.activateTile(t)
        }
        tile.onContextAction = { [weak self] action, t in
            self?.handleContextAction(action, tile: t)
        }
        if searchResults == nil {
            tile.onDragBegan = { [weak self] t, ev in
                self?.beginDrag(tile: t, event: ev)
            }
            tile.onDragMoved = { [weak self] ev in
                self?.updateDrag(event: ev)
            }
            tile.onDragEnded = { [weak self] ev in
                self?.endDrag(event: ev)
            }
        }
        return tile
    }

    private func layoutPageViews(animated: Bool) {
        let w = bounds.width
        let h = bounds.height
        let m = gridMetrics()

        for (pIdx, pageView) in pageViews.enumerated() {
            let xOffset = CGFloat(pIdx - currentPage) * w + swipeOffsetX
            let targetFrame = NSRect(x: xOffset, y: 0, width: w, height: h)
            if animated {
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.34
                    ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
                    pageView.animator().frame = targetFrame
                }
            } else {
                pageView.frame = targetFrame
            }

            for (eIdx, subview) in pageView.subviews.enumerated() {
                subview.frame = frameForSlot(index: eIdx, metrics: m)
            }
        }
    }

    func goToPage(_ page: Int, animated: Bool = true) {
        let clamped = max(0, min(page, totalPages - 1))
        currentPage = clamped
        swipeOffsetX = 0
        layoutPageViews(animated: animated)
        onPageChanged?(currentPage, totalPages)
    }

    func activateSelectedOrFirst() {
        if let results = searchResults, !results.isEmpty {
            let idx = max(0, min(selectedIndex ?? 0, results.count - 1))
            onLaunchApp?(results[idx])
        } else if let idx = selectedIndex {
            let pageTiles = tiles(onPage: currentPage)
            if idx >= 0 && idx < pageTiles.count {
                activateTile(pageTiles[idx])
            }
        }
    }

    func moveSelection(dx: Int, dy: Int) {
        let pageTiles = tiles(onPage: currentPage)
        guard !pageTiles.isEmpty else { return }

        let current = selectedIndex ?? 0
        var next = current + dx + dy * columns
        if next < 0 {
            if currentPage > 0 && dx < 0 {
                goToPage(currentPage - 1)
                let prevTiles = tiles(onPage: currentPage)
                selectedIndex = max(0, prevTiles.count - 1)
                updateSelectionUI()
                return
            }
            next = 0
        } else if next >= pageTiles.count {
            if currentPage < totalPages - 1 && dx > 0 {
                goToPage(currentPage + 1)
                selectedIndex = 0
                updateSelectionUI()
                return
            }
            next = pageTiles.count - 1
        }
        selectedIndex = next
        updateSelectionUI()
    }

    private func tiles(onPage page: Int) -> [AppTileView] {
        guard page >= 0 && page < pageViews.count else { return [] }
        return pageViews[page].subviews.compactMap { $0 as? AppTileView }
    }

    private func updateSelectionUI() {
        for (pIdx, pv) in pageViews.enumerated() {
            for (eIdx, v) in pv.subviews.enumerated() {
                if let tile = v as? AppTileView {
                    tile.isSelected = (pIdx == currentPage && eIdx == selectedIndex)
                }
            }
        }
    }

    private func activateTile(_ tile: AppTileView) {
        switch tile.content {
        case .app(let app):
            onLaunchApp?(app)
        case .folder(let folder, _):
            onOpenFolder?(folder, tile)
        }
    }

    private func handleContextAction(_ action: AppTileView.ContextAction, tile: AppTileView) {
        switch (action, tile.content) {
        case (.open, .app(let app)):
            onLaunchApp?(app)
        case (.open, .folder(let folder, _)):
            onOpenFolder?(folder, tile)
        case (.showInFinder, .app(let app)):
            onShowInFinder?(app)
        case (.hideApp, .app(let app)):
            layoutStore.hideApp(appID: app.id)
            onHideApp?(app)
        case (.renameFolder, .folder(let folder, _)):
            onOpenFolder?(folder, tile)
        default:
            break
        }
    }

    // MARK: - 2-Finger Trackpad Horizontal Swipe

    override func scrollWheel(with event: NSEvent) {
        if abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX) * 1.4 && !isSwiping {
            return
        }

        let deltaX = event.scrollingDeltaX * (event.hasPreciseScrollingDeltas ? 1.2 : 12.0)

        switch event.phase {
        case .began:
            isSwiping = true
            swipeOffsetX = 0

        case .changed:
            if !isSwiping { isSwiping = true }
            var proposed = swipeOffsetX + deltaX
            if (currentPage == 0 && proposed > 0) || (currentPage == totalPages - 1 && proposed < 0) {
                proposed = swipeOffsetX + deltaX * 0.28
            }
            swipeOffsetX = proposed
            layoutPageViews(animated: false)

        case .ended, .cancelled:
            finishSwipe(velocityHint: deltaX)

        default:
            if event.phase == [] && event.momentumPhase == [] && abs(event.scrollingDeltaX) > 2 {
                if event.scrollingDeltaX < -2 && currentPage < totalPages - 1 {
                    goToPage(currentPage + 1)
                } else if event.scrollingDeltaX > 2 && currentPage > 0 {
                    goToPage(currentPage - 1)
                }
            }
        }
    }

    private func finishSwipe(velocityHint: CGFloat) {
        isSwiping = false
        let threshold = bounds.width * 0.16
        var targetPage = currentPage
        if swipeOffsetX < -threshold || (velocityHint < -12 && swipeOffsetX < -20) {
            targetPage = min(totalPages - 1, currentPage + 1)
        } else if swipeOffsetX > threshold || (velocityHint > 12 && swipeOffsetX > 20) {
            targetPage = max(0, currentPage - 1)
        }
        goToPage(targetPage, animated: true)
    }

    // MARK: - Drag & Drop Reordering / Folder Creation

    private func beginDrag(tile: AppTileView, event: NSEvent) {
        draggedTile = tile
        let locInView = convert(event.locationInWindow, from: nil)
        let tileOriginInSelf = convert(tile.frame.origin, from: tile.superview)
        dragOffsetInTile = NSPoint(x: locInView.x - tileOriginInSelf.x, y: locInView.y - tileOriginInSelf.y)

        if let snap = tile.makeDragSnapshot() {
            let ghost = NSImageView(frame: NSRect(origin: tileOriginInSelf, size: tile.frame.size))
            ghost.image = snap
            ghost.alphaValue = 0.92
            ghost.wantsLayer = true
            ghost.layer?.transform = CATransform3DMakeScale(1.06, 1.06, 1.0)
            addSubview(ghost)
            dragGhostView = ghost
        }
    }

    private func updateDrag(event: NSEvent) {
        guard let ghost = dragGhostView else { return }
        let pt = convert(event.locationInWindow, from: nil)
        ghost.frame.origin = NSPoint(x: pt.x - dragOffsetInTile.x, y: pt.y - dragOffsetInTile.y)

        let edgeWidth: CGFloat = 56
        var edgeDir = 0
        if pt.x < edgeWidth && currentPage > 0 {
            edgeDir = -1
        } else if pt.x > bounds.width - edgeWidth && currentPage < totalPages - 1 {
            edgeDir = 1
        }

        if edgeDir != lastEdgeDirection {
            edgeTurnTimer?.invalidate()
            edgeTurnTimer = nil
            lastEdgeDirection = edgeDir
            if edgeDir != 0 {
                edgeTurnTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { [weak self] _ in
                    guard let self else { return }
                    self.goToPage(self.currentPage + edgeDir, animated: true)
                    self.lastEdgeDirection = 0
                }
            }
        }

        highlightedTargetTile?.isDropTargetHighlighted = false
        highlightedTargetTile = nil

        if let source = draggedTile, case .app = source.content {
            for candidate in tiles(onPage: currentPage) where candidate !== source {
                let centerInSelf = convert(NSPoint(x: candidate.bounds.midX, y: candidate.bounds.midY), from: candidate)
                if hypot(pt.x - centerInSelf.x, pt.y - centerInSelf.y) < 44 {
                    candidate.isDropTargetHighlighted = true
                    highlightedTargetTile = candidate
                    break
                }
            }
        }
    }

    private func endDrag(event: NSEvent) {
        edgeTurnTimer?.invalidate()
        edgeTurnTimer = nil
        lastEdgeDirection = 0

        let pt = convert(event.locationInWindow, from: nil)
        let source = draggedTile
        let folderTarget = highlightedTargetTile

        highlightedTargetTile?.isDropTargetHighlighted = false
        highlightedTargetTile = nil
        dragGhostView?.removeFromSuperview()
        dragGhostView = nil
        draggedTile = nil

        guard let source else { return }

        if let folderTarget {
            layoutStore.combineEntries(
                sourcePage: source.pageIndex,
                sourceIndex: source.entryIndex,
                targetPage: folderTarget.pageIndex,
                targetIndex: folderTarget.entryIndex
            )
            onLayoutMutated?()
            return
        }

        let m = gridMetrics()
        let col = max(0, min(columns - 1, Int((pt.x - m.originX) / m.cellW)))
        let row = max(0, min(rows - 1, Int((m.originY - pt.y) / m.cellH)))
        let targetSlot = row * columns + col

        layoutStore.moveEntry(
            fromPage: source.pageIndex,
            fromIndex: source.entryIndex,
            toPage: currentPage,
            toIndex: targetSlot,
            pageCapacity: columns * rows
        )
        onLayoutMutated?()
    }

    // MARK: - Background Click

    override func mouseDown(with event: NSEvent) {
        bgMouseDownPoint = convert(event.locationInWindow, from: nil)
    }

    override func mouseUp(with event: NSEvent) {
        guard let down = bgMouseDownPoint else { return }
        bgMouseDownPoint = nil
        let up = convert(event.locationInWindow, from: nil)
        if hypot(up.x - down.x, up.y - down.y) < 6 {
            onBackgroundClick?()
        }
    }
}
