import AppKit
import QuartzCore

final class PinchPadPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

final class OverlayWindowController: NSWindowController {
    var onDismissed: ((_ launchedApp: Bool) -> Void)?
    var onHideApp: ((AppItem) -> Void)?
    var onRefreshRequested: (() -> Void)?

    private let layoutStore: LayoutStore
    private var settings: AppSettings
    private var apps: [AppItem]

    private let rootContainer = NSView()
    private let backdropView = LaunchpadBackdropView()
    private let searchBar = SearchBarView()
    private let gridView: PaginatedGridView
    private let pageDots = PageDotsView()
    private var folderModal: FolderModalView?

    let screenNumber: CGDirectDisplayID
    let screenVisibleFrame: NSRect
    private(set) var isPresented: Bool = false
    private var isTornDown: Bool = false

    private var keyMonitor: Any?
    private var spaceObserver: NSObjectProtocol?
    private var appActivationObserver: NSObjectProtocol?
    private var isClosing = false
    private(set) var currentVisibility: CGFloat = 0.0

    static func currentScreenMetrics() -> (screen: NSScreen, number: CGDirectDisplayID, visibleFrame: NSRect)? {
        guard let screen = screenUnderMouse() else { return nil }
        let num = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
        return (screen, CGDirectDisplayID(num), screen.visibleFrame)
    }

    init?(apps: [AppItem], layoutStore: LayoutStore, settings: AppSettings) {
        guard let metrics = Self.currentScreenMetrics() else {
            return nil
        }
        self.screenNumber = metrics.number
        self.screenVisibleFrame = metrics.visibleFrame
        self.apps = apps
        self.layoutStore = layoutStore
        self.settings = settings
        self.gridView = PaginatedGridView(frame: .zero, layoutStore: layoutStore)

        let frame = metrics.screen.frame

        let panel = PinchPadPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = settings.hideMenuBarAndDock
            ? NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 1)
            : NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) - 1)
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.isMovable = false
        panel.hidesOnDeactivate = false

        super.init(window: panel)
        setupUI(screen: metrics.screen)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        removeActiveObservers()
    }

    private static func screenUnderMouse() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
    }

    private func setupUI(screen: NSScreen) {
        guard let panel = window else { return }

        rootContainer.frame = NSRect(origin: .zero, size: screen.frame.size)
        rootContainer.wantsLayer = true
        rootContainer.appearance = NSAppearance(named: .darkAqua)
        panel.contentView = rootContainer

        backdropView.translatesAutoresizingMaskIntoConstraints = false
        backdropView.configure(for: screen)
        backdropView.onBackgroundClick = { [weak self] in
            self?.dismiss(launchedApp: false)
        }
        rootContainer.addSubview(backdropView)

        searchBar.wantsLayer = true
        searchBar.translatesAutoresizingMaskIntoConstraints = false
        searchBar.onQueryChanged = { [weak self] q in
            guard let self else { return }
            self.gridView.reload(
                apps: self.apps,
                columns: self.settings.columns,
                rows: self.settings.rows,
                iconScale: CGFloat(self.settings.iconScale),
                searchQuery: q
            )
        }
        searchBar.onSubmit = { [weak self] in
            self?.gridView.activateSelectedOrFirst()
        }
        searchBar.onEscape = { [weak self] in
            self?.handleEscape()
        }
        rootContainer.addSubview(searchBar)

        gridView.translatesAutoresizingMaskIntoConstraints = false
        gridView.verticalScrollPageMode = settings.verticalScrollPageMode
        gridView.onLaunchApp = { [weak self] app in
            self?.launchApp(app)
        }
        gridView.onOpenFolder = { [weak self] folder, _ in
            self?.openFolder(folder, focusTitle: false)
        }
        gridView.onRenameFolder = { [weak self] folder, _ in
            self?.openFolder(folder, focusTitle: true)
        }
        gridView.onPageChanged = { [weak self] current, total in
            guard let self else { return }
            let hideDots = (self.gridView.searchResults != nil) || (total <= 1)
            self.pageDots.update(pageCount: total, currentPage: current)
            self.pageDots.isHidden = hideDots
        }
        gridView.onShowInFinder = { [weak self] app in
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: app.path)])
            self?.dismiss(launchedApp: true)
        }
        gridView.onHideApp = { [weak self] app in
            self?.onHideApp?(app)
        }
        gridView.onLayoutMutated = { [weak self] in
            guard let self else { return }
            self.gridView.reload(
                apps: self.apps,
                columns: self.settings.columns,
                rows: self.settings.rows,
                iconScale: CGFloat(self.settings.iconScale),
                searchQuery: self.searchBar.query
            )
        }
        gridView.onBackgroundClick = { [weak self] in
            self?.dismiss(launchedApp: false)
        }
        rootContainer.addSubview(gridView)

        pageDots.translatesAutoresizingMaskIntoConstraints = false
        pageDots.onSelectPage = { [weak self] page in
            self?.gridView.goToPage(page, animated: true)
        }
        rootContainer.addSubview(pageDots)

        let leftDockInset = settings.hideMenuBarAndDock ? 0 : max(0, screen.visibleFrame.minX - screen.frame.minX)
        let rightDockInset = settings.hideMenuBarAndDock ? 0 : max(0, screen.frame.maxX - screen.visibleFrame.maxX)
        let bottomDockInset = settings.hideMenuBarAndDock ? 0 : max(0, screen.visibleFrame.minY - screen.frame.minY)
        let menuBarTopInset = settings.hideMenuBarAndDock ? 0 : max(0, screen.frame.maxY - screen.visibleFrame.maxY)
        let notchTopInset = screen.safeAreaInsets.top

        let searchTopInset = max(20, max(notchTopInset, menuBarTopInset) + 10)
        let dotsBottomInset = max(22, bottomDockInset + 12)
        let horizontalCenterOffset = (leftDockInset - rightDockInset) * 0.5

        NSLayoutConstraint.activate([
            backdropView.leadingAnchor.constraint(equalTo: rootContainer.leadingAnchor),
            backdropView.trailingAnchor.constraint(equalTo: rootContainer.trailingAnchor),
            backdropView.topAnchor.constraint(equalTo: rootContainer.topAnchor),
            backdropView.bottomAnchor.constraint(equalTo: rootContainer.bottomAnchor),

            searchBar.topAnchor.constraint(equalTo: rootContainer.topAnchor, constant: searchTopInset),
            searchBar.centerXAnchor.constraint(equalTo: rootContainer.centerXAnchor, constant: horizontalCenterOffset),
            searchBar.widthAnchor.constraint(equalToConstant: 260),
            searchBar.heightAnchor.constraint(equalToConstant: 34),

            pageDots.bottomAnchor.constraint(equalTo: rootContainer.bottomAnchor, constant: -dotsBottomInset),
            pageDots.centerXAnchor.constraint(equalTo: rootContainer.centerXAnchor, constant: horizontalCenterOffset),
            pageDots.heightAnchor.constraint(equalToConstant: 14),

            gridView.topAnchor.constraint(equalTo: searchBar.bottomAnchor, constant: 8),
            gridView.bottomAnchor.constraint(equalTo: pageDots.topAnchor, constant: -8),
            gridView.leadingAnchor.constraint(equalTo: rootContainer.leadingAnchor, constant: leftDockInset),
            gridView.trailingAnchor.constraint(equalTo: rootContainer.trailingAnchor, constant: -rightDockInset)
        ])

        rootContainer.layoutSubtreeIfNeeded()

        gridView.reload(
            apps: apps,
            columns: settings.columns,
            rows: settings.rows,
            iconScale: CGFloat(settings.iconScale),
            searchQuery: ""
        )
    }

    // MARK: - Apple macOS 15 Decoupled Interactive Pinch & Spread

    private func centeredScaleTransform(_ scale: CGFloat, in view: NSView) -> CATransform3D {
        let cx = view.bounds.midX
        let cy = view.bounds.midY
        var t = CATransform3DIdentity
        t = CATransform3DTranslate(t, cx, cy, 0)
        t = CATransform3DScale(t, scale, scale, 1.0)
        t = CATransform3DTranslate(t, -cx, -cy, 0)
        return t
    }

    private func setGridRasterized(_ enabled: Bool) {
        guard let layer = gridView.layer else { return }
        layer.shouldRasterize = enabled
        if enabled {
            layer.rasterizationScale = window?.backingScaleFactor ?? 2.0
        }
    }

    private func installActiveObservers() {
        if keyMonitor == nil {
            installKeyMonitor()
        }
        if spaceObserver == nil {
            spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.activeSpaceDidChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.dismiss(launchedApp: true, targetZoomOut: 1.0, duration: 0.08)
            }
        }
        if appActivationObserver == nil {
            appActivationObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] note in
                guard let self else { return }
                let activated = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                if activated?.bundleIdentifier != Bundle.main.bundleIdentifier {
                    self.dismiss(launchedApp: true, targetZoomOut: 1.0, duration: 0.08)
                }
            }
        }
    }

    private func removeActiveObservers() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        if let spaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver)
            self.spaceObserver = nil
        }
        if let appActivationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(appActivationObserver)
            self.appActivationObserver = nil
        }
    }

    private func prepareForPresentation(screen: NSScreen?) {
        isClosing = false
        isPresented = true
        if let screen {
            backdropView.configure(for: screen)
        }
        gridView.clearSelection()
        closeFolderModal(animated: false)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gridView.layer?.transform = CATransform3DIdentity
        CATransaction.commit()
        installActiveObservers()
    }

    func teardown() {
        guard !isTornDown else { return }
        isTornDown = true
        isPresented = false
        removeActiveObservers()
        gridView.cancelPendingWork()
        closeFolderModal(animated: false)
        backdropView.clearWallpaper()
        window?.orderOut(nil)
        window?.contentView = nil
        window?.close()
    }

    func beginInteractiveOpen(screen: NSScreen? = nil) {
        guard let panel = window, !isTornDown else { return }
        prepareForPresentation(screen: screen)
        panel.orderFrontRegardless()
        panel.contentView?.layoutSubtreeIfNeeded()
        setGridRasterized(true)
        applyInteractiveProgress(0.0)
    }

    func beginInteractiveClose() {
        guard !isClosing, isPresented else { return }
        setGridRasterized(true)
    }

    func applyInteractiveProgress(_ rawProgress: CGFloat) {
        guard !isClosing else { return }
        let v = max(0, min(1, rawProgress))
        let overshoot = max(0, rawProgress - 1.0)
        currentVisibility = v

        let backdropAlpha = pow(v, 0.72)
        let t = max(0, min(1, (v - 0.04) / 0.86))
        let uiAlpha = t * t * (3.0 - 2.0 * t)
        let gridScale = (1.0 + 0.26 * pow(1.0 - v, 1.35)) - (overshoot * 0.22)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        rootContainer.alphaValue = 1.0
        backdropView.alphaValue = backdropAlpha
        gridView.alphaValue = uiAlpha
        searchBar.alphaValue = uiAlpha
        pageDots.alphaValue = uiAlpha

        if let layer = gridView.layer {
            layer.transform = centeredScaleTransform(gridScale, in: gridView)
        }
        CATransaction.commit()
    }

    func finishInteractive(commitOpen: Bool, velocity: CGFloat = 0) {
        guard !isClosing, let panel = window else { return }
        if commitOpen {
            currentVisibility = 1.0
            panel.orderFrontRegardless()
            panel.makeKey()
            panel.makeFirstResponder(nil)

            let initVel = max(-10, min(10, abs(velocity) * 2.5))

            if let layer = gridView.layer {
                let currentTransform = layer.presentation()?.transform ?? layer.transform
                setGridRasterized(true)
                let spring = CASpringAnimation(keyPath: "transform")
                spring.fromValue = NSValue(caTransform3D: currentTransform)
                spring.toValue = NSValue(caTransform3D: CATransform3DIdentity)
                spring.initialVelocity = initVel
                spring.damping = 26
                spring.stiffness = 380
                spring.mass = 0.85
                spring.duration = spring.settlingDuration
                layer.transform = CATransform3DIdentity
                layer.add(spring, forKey: "commitTransform")
            }

            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.18
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                backdropView.animator().alphaValue = 1.0
                gridView.animator().alphaValue = 1.0
                searchBar.animator().alphaValue = 1.0
                pageDots.animator().alphaValue = 1.0
            }, completionHandler: { [weak self] in
                self?.setGridRasterized(false)
            })
        } else {
            let duration = max(0.10, min(0.18, 0.16 * max(0.3, currentVisibility)))
            dismiss(launchedApp: false, targetZoomOut: 1.24, duration: duration)
        }
    }

    func showOverlay(screen: NSScreen? = nil) {
        guard let panel = window, !isTornDown else { return }
        currentVisibility = 1.0
        prepareForPresentation(screen: screen)

        backdropView.alphaValue = 0
        gridView.alphaValue = 0
        searchBar.alphaValue = 0
        pageDots.alphaValue = 0
        panel.orderFrontRegardless()
        panel.makeKey()
        panel.makeFirstResponder(nil)
        panel.contentView?.layoutSubtreeIfNeeded()
        setGridRasterized(true)

        if let layer = gridView.layer {
            let spring = CASpringAnimation(keyPath: "transform")
            spring.fromValue = NSValue(caTransform3D: centeredScaleTransform(1.14, in: gridView))
            spring.toValue = NSValue(caTransform3D: CATransform3DIdentity)
            spring.damping = 26
            spring.stiffness = 380
            spring.mass = 0.85
            spring.duration = spring.settlingDuration
            layer.transform = CATransform3DIdentity
            layer.add(spring, forKey: "openTransform")
        }

        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.20
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            backdropView.animator().alphaValue = 1.0
            gridView.animator().alphaValue = 1.0
            searchBar.animator().alphaValue = 1.0
            pageDots.animator().alphaValue = 1.0
        }, completionHandler: { [weak self] in
            self?.setGridRasterized(false)
        })
    }

    func dismiss(launchedApp: Bool, targetZoomOut: CGFloat = 1.18, duration: TimeInterval = 0.15) {
        guard !isClosing, isPresented, let panel = window else { return }
        isClosing = true
        currentVisibility = 0.0

        closeFolderModal(animated: false)
        removeActiveObservers()
        gridView.cancelPendingWork()

        setGridRasterized(true)
        if let layer = gridView.layer {
            let currentTransform = layer.presentation()?.transform ?? layer.transform
            let targetTransform = centeredScaleTransform(targetZoomOut, in: gridView)
            let anim = CABasicAnimation(keyPath: "transform")
            anim.fromValue = NSValue(caTransform3D: currentTransform)
            anim.toValue = NSValue(caTransform3D: targetTransform)
            anim.duration = duration
            anim.timingFunction = CAMediaTimingFunction(name: .easeIn)
            layer.transform = targetTransform
            layer.add(anim, forKey: "closeTransform")
        }

        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = duration
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            backdropView.animator().alphaValue = 0
            gridView.animator().alphaValue = 0
            searchBar.animator().alphaValue = 0
            pageDots.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            guard let self else { return }
            self.setGridRasterized(false)
            panel.orderOut(nil)
            if !self.searchBar.query.isEmpty {
                self.searchBar.clear()
            }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            self.gridView.layer?.transform = CATransform3DIdentity
            CATransaction.commit()
            self.isPresented = false
            self.isClosing = false
            self.onDismissed?(launchedApp)
        })
    }

    func updateInputSettings(_ updatedSettings: AppSettings) {
        self.settings = updatedSettings
        gridView.verticalScrollPageMode = updatedSettings.verticalScrollPageMode
    }

    func updateCatalog(_ newApps: [AppItem], settings updatedSettings: AppSettings? = nil) {
        if let updatedSettings {
            self.settings = updatedSettings
            gridView.verticalScrollPageMode = updatedSettings.verticalScrollPageMode
        }
        apps = newApps
        gridView.reload(
            apps: apps,
            columns: settings.columns,
            rows: settings.rows,
            iconScale: CGFloat(settings.iconScale),
            searchQuery: searchBar.query
        )
    }

    private func launchApp(_ app: AppItem) {
        let url = URL(fileURLWithPath: app.path)
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: config) { _, _ in }
        dismiss(launchedApp: true)
    }

    private func openFolder(_ folder: FolderItem, focusTitle: Bool = false) {
        closeFolderModal(animated: false)
        let appMap = Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0) })
        let folderApps = folder.appIDs.compactMap { appMap[$0] }

        let modal = FolderModalView(frame: rootContainer.bounds, folder: folder, apps: folderApps, focusTitle: focusTitle)
        modal.autoresizingMask = [.width, .height]
        modal.onLaunchApp = { [weak self] app in
            self?.launchApp(app)
        }
        modal.onRenameFolder = { [weak self] folderID, newName in
            guard let self else { return }
            self.layoutStore.renameFolder(folderID: folderID, newName: newName)
            self.gridView.reload(
                apps: self.apps,
                columns: self.settings.columns,
                rows: self.settings.rows,
                iconScale: CGFloat(self.settings.iconScale),
                searchQuery: self.searchBar.query
            )
        }
        modal.onRemoveAppFromFolder = { [weak self] appID, folderID in
            guard let self else { return }
            self.layoutStore.removeAppFromFolder(
                appID: appID,
                folderID: folderID,
                targetPage: self.gridView.currentPage,
                pageCapacity: self.settings.pageCapacity
            )
            self.closeFolderModal()
            self.gridView.reload(
                apps: self.apps,
                columns: self.settings.columns,
                rows: self.settings.rows,
                iconScale: CGFloat(self.settings.iconScale),
                searchQuery: self.searchBar.query
            )
        }
        modal.onClose = { [weak self] in
            self?.closeFolderModal()
        }
        rootContainer.addSubview(modal)
        folderModal = modal
    }

    private func closeFolderModal(animated: Bool = true) {
        guard let modal = folderModal else { return }
        folderModal = nil
        modal.commitRenameIfNeeded()
        if animated {
            modal.animateOut { [weak modal] in
                modal?.removeFromSuperview()
            }
        } else {
            modal.removeFromSuperview()
        }
    }

    private func handleEscape() {
        if folderModal != nil {
            closeFolderModal(animated: true)
            return
        }
        if !searchBar.query.isEmpty {
            searchBar.clear()
            return
        }
        dismiss(launchedApp: false)
    }

    private func installKeyMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window == self.window else { return event }

            if let modal = self.folderModal {
                if let responder = self.window?.firstResponder as? NSTextView,
                   responder.isDescendant(of: modal) {
                    if event.keyCode == 53 {
                        self.closeFolderModal(animated: true)
                        return nil
                    }
                    return event
                }
                if event.keyCode == 53 {
                    self.closeFolderModal(animated: true)
                }
                return nil
            }

            switch event.keyCode {
            case 53:
                self.handleEscape()
                return nil
            case 36, 76:
                self.gridView.activateSelectedOrFirst()
                return nil
            case 123:
                if self.searchBar.query.isEmpty {
                    if event.modifierFlags.contains(.command) {
                        self.gridView.goToPage(self.gridView.currentPage - 1)
                    } else {
                        self.gridView.moveSelection(dx: -1, dy: 0)
                    }
                    return nil
                }
                if self.settings.searchArrowKeyMode == .navigateApps,
                   !event.modifierFlags.contains(.option),
                   !event.modifierFlags.contains(.shift) {
                    self.gridView.moveSelection(dx: -1, dy: 0)
                    return nil
                }
                return event
            case 124:
                if self.searchBar.query.isEmpty {
                    if event.modifierFlags.contains(.command) {
                        self.gridView.goToPage(self.gridView.currentPage + 1)
                    } else {
                        self.gridView.moveSelection(dx: 1, dy: 0)
                    }
                    return nil
                }
                if self.settings.searchArrowKeyMode == .navigateApps,
                   !event.modifierFlags.contains(.option),
                   !event.modifierFlags.contains(.shift) {
                    self.gridView.moveSelection(dx: 1, dy: 0)
                    return nil
                }
                return event
            case 125:
                self.gridView.moveSelection(dx: 0, dy: 1)
                return nil
            case 126:
                self.gridView.moveSelection(dx: 0, dy: -1)
                return nil
            case 116:
                if self.searchBar.query.isEmpty {
                    self.gridView.goToPage(self.gridView.currentPage - 1)
                }
                return nil
            case 121:
                if self.searchBar.query.isEmpty {
                    self.gridView.goToPage(self.gridView.currentPage + 1)
                }
                return nil
            default:
                break
            }

            if event.keyCode != 49,
               !event.modifierFlags.contains(.command),
               !event.modifierFlags.contains(.control),
               !event.modifierFlags.contains(.option),
               let chars = event.characters,
               !chars.isEmpty {
                let hasOnlyPrintableChars = !chars.unicodeScalars.contains { scalar in
                    CharacterSet.controlCharacters.contains(scalar) ||
                    (scalar.value >= 0xF700 && scalar.value <= 0xF8FF)
                }
                if hasOnlyPrintableChars && !(self.window?.firstResponder is NSTextView) {
                    self.closeFolderModal()
                    self.searchBar.focusAndAppend(chars)
                    return nil
                }
            }

            return event
        }
    }
}
