import AppKit
import QuartzCore

final class PaginatedGridView: NSView {
    var onLaunchApp: ((AppItem) -> Void)?
    var onOpenFolder: ((FolderItem, AppTileView) -> Void)?
    var onRenameFolder: ((FolderItem, AppTileView) -> Void)?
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
    private var pageViews: [NSView] = []
    private var tileViews: [AppTileView] = []
    private var populatedPages: Set<Int> = []

    private(set) var currentPage: Int = 0
    private(set) var searchResults: [AppItem]?
    private var selectedIndex: Int?

    var verticalScrollPageMode: AppSettings.VerticalScrollPageMode = .mouseWheelOnly

    // 2-finger swipe & vertical scroll state
    private var swipeOffsetX: CGFloat = 0
    private var lastSwipeDeltaX: CGFloat = 0
    private var isSwiping = false
    private var lastVerticalPageTurnTime: CFTimeInterval = 0
    private var trackpadVerticalAccumY: CGFloat = 0

    // Drag & Drop live reordering state
    private var draggedTile: AppTileView?
    private var dragGhostView: NSImageView?
    private var dragOffsetInTile: NSPoint = .zero
    private var dragSourcePage: Int = 0
    private var dragSourceIndex: Int = 0
    private var previewSlot: Int = 0

    private var reorderDwellTimer: Timer?
    private var pendingReorderSlot: Int?
    private var pendingFolderTarget: AppTileView?

    private var edgeTurnTimer: Timer?
    private var lastEdgeDirection: Int = 0
    private let leftEdgeChevron = NSImageView()
    private let rightEdgeChevron = NSImageView()

    private var bgMouseDownPoint: NSPoint?
    private var mouseTrackingArea: NSTrackingArea?
    private var keyboardNavMouseOrigin: NSPoint?

    init(frame: NSRect, layoutStore: LayoutStore) {
        self.layoutStore = layoutStore
        self.currentPage = max(0, min(layoutStore.state.lastPageIndex, max(0, layoutStore.state.pages.count - 1)))
        super.init(frame: frame)
        setup()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        edgeTurnTimer?.invalidate()
        reorderDwellTimer?.invalidate()
    }

    private func setup() {
        wantsLayer = true
        appearance = NSAppearance(named: .darkAqua)
        pagesContainer.wantsLayer = true
        pagesContainer.frame = bounds
        pagesContainer.autoresizingMask = [.width, .height]
        addSubview(pagesContainer)

        setupEdgeChevron(leftEdgeChevron, symbolName: "chevron.left.circle.fill")
        setupEdgeChevron(rightEdgeChevron, symbolName: "chevron.right.circle.fill")
        addSubview(leftEdgeChevron)
        addSubview(rightEdgeChevron)
    }

    private func setupEdgeChevron(_ view: NSImageView, symbolName: String) {
        if let sym = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil) {
            let cfg = NSImage.SymbolConfiguration(pointSize: 28, weight: .regular)
            view.image = sym.withSymbolConfiguration(cfg)
        }
        view.contentTintColor = NSColor.white.withAlphaComponent(0.82)
        view.alphaValue = 0
        view.wantsLayer = true
    }

    func reload(apps: [AppItem], columns: Int, rows: Int, iconScale: CGFloat, searchQuery: String) {
        let newCols = max(4, columns)
        let newRows = max(3, rows)
        let newScale = max(0.75, min(1.30, iconScale))
        let layoutSame = (self.columns == newCols && self.rows == newRows && abs(self.iconScale - newScale) < 0.001)

        self.lastApps = apps
        self.columns = newCols
        self.rows = newRows
        self.iconScale = newScale
        self.lastSearchQuery = searchQuery
        self.appMap = Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0) })

        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            if searchResults != nil {
                currentPage = max(0, min(layoutStore.state.lastPageIndex, max(0, layoutStore.state.pages.count - 1)))
            }
            searchResults = nil
        } else {
            let filtered = fuzzyFilter(apps: apps, query: trimmed)
            if layoutSame, !pageViews.isEmpty, let prev = searchResults, prev.map(\.id) == filtered.map(\.id) {
                searchResults = filtered
                return
            }
            searchResults = filtered
            currentPage = 0
        }

        selectedIndex = searchResults?.isEmpty == false ? 0 : nil
        rebuildPages()
    }

    func cancelPendingWork() {
        reorderDwellTimer?.invalidate()
        reorderDwellTimer = nil
        edgeTurnTimer?.invalidate()
        edgeTurnTimer = nil
        lastEdgeDirection = 0
        pendingReorderSlot = nil
        leftEdgeChevron.alphaValue = 0
        rightEdgeChevron.alphaValue = 0
        pendingFolderTarget?.isDropTargetHighlighted = false
        pendingFolderTarget = nil
        dragGhostView?.removeFromSuperview()
        dragGhostView = nil
        if let dragged = draggedTile {
            dragged.alphaValue = 1.0
            draggedTile = nil
            updatePagePositions(animated: false)
            layoutPageTiles()
        }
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
        pagesContainer.frame = bounds
        leftEdgeChevron.frame = NSRect(x: 16, y: (bounds.height - 34) * 0.5, width: 34, height: 34)
        rightEdgeChevron.frame = NSRect(x: bounds.width - 50, y: (bounds.height - 34) * 0.5, width: 34, height: 34)

        if bounds.width > 100 && bounds.height > 100 && !lastApps.isEmpty {
            let m = gridMetrics()
            if abs(m.iconSize - lastBuiltIconSize) >= 2 && draggedTile == nil {
                rebuildPages()
                return
            }
        }
        if draggedTile == nil {
            updatePagePositions(animated: false)
            layoutPageTiles()
        }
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
        populatedPages.removeAll()
        pageViews.forEach { $0.removeFromSuperview() }
        pageViews.removeAll()
        tileViews.removeAll()

        let pageCount = totalPages
        currentPage = max(0, min(currentPage, pageCount - 1))

        let m = gridMetrics()
        lastBuiltIconSize = m.iconSize

        for _ in 0..<pageCount {
            let pageView = NSView(frame: bounds)
            pageView.wantsLayer = true
            pagesContainer.addSubview(pageView)
            pageViews.append(pageView)
        }

        populatePage(currentPage)
        updatePagePositions(animated: false)
        layoutPageTiles()
        onPageChanged?(currentPage, pageCount)
    }

    private func populatePage(_ pIdx: Int) {
        guard pIdx >= 0, pIdx < pageViews.count, !populatedPages.contains(pIdx) else { return }
        populatedPages.insert(pIdx)

        let pageView = pageViews[pIdx]
        let cap = max(1, columns * rows)
        let m = gridMetrics()

        if let results = searchResults {
            let start = pIdx * cap
            let end = min(start + cap, results.count)
            if start < end {
                let slice = results[start..<end]
                for (eIdx, app) in slice.enumerated() {
                    let tile = makeTile(content: .app(app), pageIndex: pIdx, entryIndex: eIdx, iconSize: m.iconSize)
                    tile.isSelected = (pIdx == 0 && eIdx == selectedIndex)
                    tile.frame = frameForSlot(index: eIdx, metrics: m)
                    pageView.addSubview(tile)
                    tileViews.append(tile)
                }
            }
        } else {
            guard pIdx < layoutStore.state.pages.count else { return }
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
                tile.frame = frameForSlot(index: eIdx, metrics: m)
                pageView.addSubview(tile)
                tileViews.append(tile)
            }
        }
    }

    private func makeTile(content: AppTileView.Content, pageIndex: Int, entryIndex: Int, iconSize: CGFloat) -> AppTileView {
        let tile = AppTileView(frame: .zero, content: content, pageIndex: pageIndex, entryIndex: entryIndex, iconSize: iconSize)
        tile.onActivate = { [weak self] t in
            self?.activateTile(t)
        }
        tile.onContextAction = { [weak self] action, t in
            self?.handleContextAction(action, tile: t)
        }
        tile.isHoverEnabled = { [weak self] in
            guard let self else { return false }
            return !self.isSwiping && self.draggedTile == nil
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

    private func updatePagePositions(animated: Bool) {
        let w = bounds.width
        let h = bounds.height

        for (pIdx, pageView) in pageViews.enumerated() {
            let xOffset = CGFloat(pIdx - currentPage) * w + swipeOffsetX
            let targetFrame = NSRect(x: xOffset, y: 0, width: w, height: h)
            if animated {
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.30
                    ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
                    pageView.animator().frame = targetFrame
                }
            } else {
                pageView.frame = targetFrame
            }
        }
    }

    private func layoutPageTiles() {
        let m = gridMetrics()
        for pageView in pageViews where !pageView.subviews.isEmpty {
            for (eIdx, subview) in pageView.subviews.enumerated() {
                subview.frame = frameForSlot(index: eIdx, metrics: m)
            }
        }
    }

    func goToPage(_ page: Int, animated: Bool = true) {
        let clamped = max(0, min(page, totalPages - 1))
        populatePage(clamped)
        populatePage(clamped - 1)
        populatePage(clamped + 1)
        currentPage = clamped
        if searchResults == nil {
            layoutStore.setLastPageIndex(currentPage)
        }
        swipeOffsetX = 0
        lastSwipeDeltaX = 0
        updatePagePositions(animated: animated)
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

    func clearSelection() {
        keyboardNavMouseOrigin = nil
        guard selectedIndex != nil else { return }
        selectedIndex = nil
        updateSelectionUI()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let mouseTrackingArea {
            removeTrackingArea(mouseTrackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        mouseTrackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        guard selectedIndex != nil, searchResults == nil else { return }
        let pt = convert(event.locationInWindow, from: nil)
        if let origin = keyboardNavMouseOrigin {
            if hypot(pt.x - origin.x, pt.y - origin.y) > 4.0 {
                clearSelection()
            }
        } else {
            keyboardNavMouseOrigin = pt
        }
    }

    func moveSelection(dx: Int, dy: Int) {
        let pageTiles = tiles(onPage: currentPage)
        guard !pageTiles.isEmpty else { return }

        if let win = window {
            keyboardNavMouseOrigin = convert(win.mouseLocationOutsideOfEventStream, from: nil)
        }

        guard let current = selectedIndex else {
            selectedIndex = 0
            updateSelectionUI()
            return
        }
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
            onRenameFolder?(folder, tile)
        default:
            break
        }
    }

    // MARK: - 2-Finger Trackpad Horizontal Swipe

    override func scrollWheel(with event: NSEvent) {
        if abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX) * 1.4 && !isSwiping {
            handleVerticalScroll(event)
            return
        }

        let deltaX = event.scrollingDeltaX * (event.hasPreciseScrollingDeltas ? 1.45 : 14.0)

        switch event.phase {
        case .began:
            isSwiping = true
            swipeOffsetX = 0
            lastSwipeDeltaX = 0
            populatePage(currentPage - 1)
            populatePage(currentPage + 1)

        case .changed:
            if !isSwiping {
                isSwiping = true
                populatePage(currentPage - 1)
                populatePage(currentPage + 1)
            }
            lastSwipeDeltaX = deltaX
            var proposed = swipeOffsetX + deltaX
            if (currentPage == 0 && proposed > 0) || (currentPage == totalPages - 1 && proposed < 0) {
                proposed = swipeOffsetX + deltaX * 0.28
            }
            swipeOffsetX = proposed
            updatePagePositions(animated: false)

        case .ended, .cancelled:
            finishSwipe()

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

    private func handleVerticalScroll(_ event: NSEvent) {
        guard totalPages > 1 else { return }
        guard verticalScrollPageMode != .off else { return }

        let isMouseWheel = (!event.hasPreciseScrollingDeltas) || (event.phase == [] && event.momentumPhase == [])
        if verticalScrollPageMode == .mouseWheelOnly && !isMouseWheel {
            return
        }

        let now = CACurrentMediaTime()
        if isMouseWheel {
            let dy = event.scrollingDeltaY
            guard abs(dy) >= 0.5 else { return }
            guard now - lastVerticalPageTurnTime >= 0.26 else { return }

            if dy < 0 && currentPage < totalPages - 1 {
                lastVerticalPageTurnTime = now
                goToPage(currentPage + 1, animated: true)
            } else if dy > 0 && currentPage > 0 {
                lastVerticalPageTurnTime = now
                goToPage(currentPage - 1, animated: true)
            }
            return
        }

        // Trackpad vertical scroll (only in .mouseAndTrackpad mode)
        guard event.momentumPhase == [] else { return }
        switch event.phase {
        case .began:
            trackpadVerticalAccumY = 0
        case .changed:
            trackpadVerticalAccumY += event.scrollingDeltaY
            if abs(trackpadVerticalAccumY) >= 48 && (now - lastVerticalPageTurnTime >= 0.30) {
                if trackpadVerticalAccumY < 0 && currentPage < totalPages - 1 {
                    lastVerticalPageTurnTime = now
                    trackpadVerticalAccumY = 0
                    goToPage(currentPage + 1, animated: true)
                } else if trackpadVerticalAccumY > 0 && currentPage > 0 {
                    lastVerticalPageTurnTime = now
                    trackpadVerticalAccumY = 0
                    goToPage(currentPage - 1, animated: true)
                } else {
                    trackpadVerticalAccumY = 0
                }
            }
        case .ended, .cancelled:
            trackpadVerticalAccumY = 0
        default:
            break
        }
    }

    private func finishSwipe() {
        isSwiping = false
        let threshold = bounds.width * 0.09
        var targetPage = currentPage
        if swipeOffsetX < -threshold || (lastSwipeDeltaX < -4.5 && swipeOffsetX < -24) {
            targetPage = min(totalPages - 1, currentPage + 1)
        } else if swipeOffsetX > threshold || (lastSwipeDeltaX > 4.5 && swipeOffsetX > 24) {
            targetPage = max(0, currentPage - 1)
        }
        goToPage(targetPage, animated: true)
    }

    // MARK: - Apple-Style Live Reordering Drag & Drop

    private func beginDrag(tile: AppTileView, event: NSEvent) {
        if searchResults == nil {
            clearSelection()
        }
        draggedTile = tile
        dragSourcePage = tile.pageIndex
        dragSourceIndex = tile.entryIndex
        previewSlot = tile.entryIndex
        pendingFolderTarget = nil
        pendingReorderSlot = nil
        reorderDwellTimer?.invalidate()
        reorderDwellTimer = nil

        let locInView = convert(event.locationInWindow, from: nil)
        let tileOriginInSelf = convert(tile.frame.origin, from: tile.superview)
        dragOffsetInTile = NSPoint(x: locInView.x - tileOriginInSelf.x, y: locInView.y - tileOriginInSelf.y)

        if let snap = tile.makeDragSnapshot() {
            let ghost = NSImageView(frame: NSRect(origin: tileOriginInSelf, size: tile.frame.size))
            ghost.image = snap
            ghost.alphaValue = 0.95
            ghost.wantsLayer = true
            let cx = ghost.bounds.midX
            let cy = ghost.bounds.midY
            var t = CATransform3DIdentity
            t = CATransform3DTranslate(t, cx, cy, 0)
            t = CATransform3DScale(t, 1.06, 1.06, 1.0)
            t = CATransform3DTranslate(t, -cx, -cy, 0)
            ghost.layer?.transform = t
            ghost.layer?.shadowColor = NSColor.black.withAlphaComponent(0.45).cgColor
            ghost.layer?.shadowOffset = CGSize(width: 0, height: -4)
            ghost.layer?.shadowRadius = 10
            ghost.layer?.shadowOpacity = 1.0
            addSubview(ghost)
            dragGhostView = ghost
        }
    }

    private func updateDrag(event: NSEvent) {
        guard let ghost = dragGhostView else { return }
        let pt = convert(event.locationInWindow, from: nil)
        ghost.frame.origin = NSPoint(x: pt.x - dragOffsetInTile.x, y: pt.y - dragOffsetInTile.y)

        let currentTiles = tiles(onPage: currentPage)

        // Edge page turn & indicator chevrons
        let edgeWidth: CGFloat = 56
        var edgeDir = 0
        if pt.x < edgeWidth && currentPage > 0 {
            edgeDir = -1
        } else if pt.x > bounds.width - edgeWidth {
            let canCreatePage = (currentPage == totalPages - 1) && (currentTiles.count > 1)
            if currentPage < totalPages - 1 || canCreatePage {
                edgeDir = 1
            }
        }

        if edgeDir != lastEdgeDirection {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.15
                leftEdgeChevron.animator().alphaValue = (edgeDir == -1) ? 0.9 : 0.0
                rightEdgeChevron.animator().alphaValue = (edgeDir == 1) ? 0.9 : 0.0
            }
            edgeTurnTimer?.invalidate()
            edgeTurnTimer = nil
            lastEdgeDirection = edgeDir
            if edgeDir != 0 {
                edgeTurnTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { [weak self] _ in
                    guard let self else { return }
                    if edgeDir == 1 && self.currentPage == self.totalPages - 1 {
                        let newPageIdx = self.layoutStore.createNewPageIfNeeded()
                        while self.pageViews.count <= newPageIdx {
                            let pv = NSView(frame: self.bounds)
                            pv.wantsLayer = true
                            self.pagesContainer.addSubview(pv)
                            self.pageViews.append(pv)
                        }
                    }
                    self.goToPage(self.currentPage + edgeDir, animated: true)
                    let pageCount = self.tiles(onPage: self.currentPage).count
                    self.previewSlot = (self.currentPage == self.dragSourcePage) ? self.dragSourceIndex : pageCount
                    self.reorderDwellTimer?.invalidate()
                    self.reorderDwellTimer = nil
                    self.pendingReorderSlot = nil
                    self.pendingFolderTarget?.isDropTargetHighlighted = false
                    self.pendingFolderTarget = nil
                    self.lastEdgeDirection = 0
                }
            }
        }

        // Step A — Immediate Ghost-Overlap Folder Hit-Test (anti-dodge)
        let m = gridMetrics()
        let folderHitRadius = max(44, m.iconSize * 0.56)
        var hoveredTile: AppTileView?
        if let source = draggedTile, case .app = source.content {
            let ghostIconCenter = NSPoint(
                x: ghost.frame.minX + source.iconCenterPoint.x,
                y: ghost.frame.minY + source.iconCenterPoint.y
            )
            var bestDist = folderHitRadius
            for candidate in currentTiles where candidate !== source {
                let centerInSelf = convert(candidate.iconCenterPoint, from: candidate)
                let distCursor = hypot(pt.x - centerInSelf.x, pt.y - centerInSelf.y)
                let distGhost = hypot(ghostIconCenter.x - centerInSelf.x, ghostIconCenter.y - centerInSelf.y)
                let d = min(distCursor, distGhost)
                if d < bestDist {
                    bestDist = d
                    hoveredTile = candidate
                }
            }
        }

        if let hovered = hoveredTile {
            reorderDwellTimer?.invalidate()
            reorderDwellTimer = nil
            pendingReorderSlot = nil
            if pendingFolderTarget !== hovered {
                pendingFolderTarget?.isDropTargetHighlighted = false
                pendingFolderTarget = hovered
                hovered.isDropTargetHighlighted = true
            }
            return
        } else if let prev = pendingFolderTarget {
            prev.isDropTargetHighlighted = false
            pendingFolderTarget = nil
        }

        // Step B — Anti-Dodge Reorder Dwell (0.18s)
        let col = max(0, min(columns - 1, Int((pt.x - m.originX) / m.cellW)))
        let row = max(0, min(rows - 1, Int((m.originY - pt.y) / m.cellH)))
        let nonDraggedCount = currentTiles.filter { $0 !== draggedTile }.count
        let targetSlot = max(0, min(row * columns + col, nonDraggedCount))

        if targetSlot == previewSlot {
            reorderDwellTimer?.invalidate()
            reorderDwellTimer = nil
            pendingReorderSlot = nil
        } else if pendingReorderSlot != targetSlot {
            reorderDwellTimer?.invalidate()
            pendingReorderSlot = targetSlot
            let isEmptyTrailingSlot = (targetSlot >= nonDraggedCount)
            if isEmptyTrailingSlot {
                previewSlot = targetSlot
                pendingReorderSlot = nil
                animateLivePreview(onPage: currentPage, emptySlot: targetSlot)
            } else {
                reorderDwellTimer = Timer.scheduledTimer(withTimeInterval: 0.18, repeats: false) { [weak self] _ in
                    guard let self, self.pendingFolderTarget == nil, self.pendingReorderSlot == targetSlot else { return }
                    self.previewSlot = targetSlot
                    self.pendingReorderSlot = nil
                    self.animateLivePreview(onPage: self.currentPage, emptySlot: targetSlot)
                }
            }
        }
    }

    private func animateLivePreview(onPage page: Int, emptySlot: Int) {
        let m = gridMetrics()
        let pageTiles = tiles(onPage: page).filter { $0 !== draggedTile }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.20
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
            var slot = 0
            for tile in pageTiles {
                if slot == emptySlot {
                    slot += 1
                }
                tile.animator().frame = frameForSlot(index: slot, metrics: m)
                slot += 1
            }
        }
    }

    private func endDrag(event: NSEvent) {
        edgeTurnTimer?.invalidate()
        edgeTurnTimer = nil
        reorderDwellTimer?.invalidate()
        reorderDwellTimer = nil
        lastEdgeDirection = 0

        leftEdgeChevron.alphaValue = 0
        rightEdgeChevron.alphaValue = 0

        let folderTarget = pendingFolderTarget
        let dropSlot = pendingReorderSlot ?? previewSlot
        pendingFolderTarget?.isDropTargetHighlighted = false
        pendingFolderTarget = nil
        pendingReorderSlot = nil

        dragGhostView?.removeFromSuperview()
        dragGhostView = nil

        let source = draggedTile
        source?.alphaValue = 1.0
        draggedTile = nil
        guard source != nil else { return }

        if let folderTarget {
            layoutStore.combineEntries(
                sourcePage: dragSourcePage,
                sourceIndex: dragSourceIndex,
                targetPage: folderTarget.pageIndex,
                targetIndex: folderTarget.entryIndex
            )
            onLayoutMutated?()
            return
        }

        layoutStore.moveEntry(
            fromPage: dragSourcePage,
            fromIndex: dragSourceIndex,
            toPage: currentPage,
            toIndex: dropSlot,
            pageCapacity: columns * rows
        )
        onLayoutMutated?()
    }

    // MARK: - Background Click

    override func mouseDown(with event: NSEvent) {
        if searchResults == nil {
            clearSelection()
        }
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
