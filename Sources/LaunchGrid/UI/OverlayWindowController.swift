import AppKit
import QuartzCore

final class LaunchGridPanel: NSPanel {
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

    private var keyMonitor: Any?
    private var isClosing = false
    private var previousApp: NSRunningApplication?
    private var savedPresentationOptions: NSApplication.PresentationOptions = []
    private(set) var currentVisibility: CGFloat = 0.0

    init?(apps: [AppItem], layoutStore: LayoutStore, settings: AppSettings) {
        guard let targetScreen = Self.screenUnderMouse() else {
            return nil
        }
        self.apps = apps
        self.layoutStore = layoutStore
        self.settings = settings
        self.gridView = PaginatedGridView(frame: .zero, layoutStore: layoutStore)

        let frame = targetScreen.frame

        let panel = LaunchGridPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) - 1)
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.isMovable = false
        panel.hidesOnDeactivate = false

        super.init(window: panel)
        setupUI(screen: targetScreen)
        installKeyMonitor()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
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
        gridView.onLaunchApp = { [weak self] app in
            self?.launchApp(app)
        }
        gridView.onOpenFolder = { [weak self] folder, _ in
            self?.openFolder(folder)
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
            guard let self else { return }
            self.onHideApp?(app)
            self.gridView.reload(
                apps: self.apps,
                columns: self.settings.columns,
                rows: self.settings.rows,
                iconScale: CGFloat(self.settings.iconScale),
                searchQuery: self.searchBar.query
            )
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

        let leftDockInset = max(0, screen.visibleFrame.minX - screen.frame.minX)
        let rightDockInset = max(0, screen.frame.maxX - screen.visibleFrame.maxX)
        let bottomDockInset = max(0, screen.visibleFrame.minY - screen.frame.minY)
        let notchTopInset = screen.safeAreaInsets.top

        let searchTopInset = max(20, notchTopInset + 10)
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

    func beginInteractiveOpen() {
        guard let panel = window else { return }
        let front = NSWorkspace.shared.frontmostApplication
        if front?.bundleIdentifier != Bundle.main.bundleIdentifier {
            previousApp = front
        }

        savedPresentationOptions = NSApp.presentationOptions
        NSApp.presentationOptions = [.autoHideMenuBar]

        applyInteractiveProgress(0.0)
        panel.orderFront(nil)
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
        let searchScale = (1.0 + 0.08 * (1.0 - v)) - (overshoot * 0.06)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        rootContainer.alphaValue = 1.0
        backdropView.alphaValue = backdropAlpha
        gridView.alphaValue = uiAlpha
        searchBar.alphaValue = uiAlpha
        pageDots.alphaValue = uiAlpha

        if let layer = gridView.layer {
            layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            layer.position = CGPoint(x: gridView.frame.midX, y: gridView.frame.midY)
            layer.transform = CATransform3DMakeScale(gridScale, gridScale, 1.0)
        }
        if let sLayer = searchBar.layer {
            sLayer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            sLayer.position = CGPoint(x: searchBar.frame.midX, y: searchBar.frame.midY)
            sLayer.transform = CATransform3DMakeScale(searchScale, searchScale, 1.0)
        }
        CATransaction.commit()
    }

    func finishInteractive(commitOpen: Bool, velocity: CGFloat = 0) {
        guard !isClosing, let panel = window else { return }
        if commitOpen {
            currentVisibility = 1.0
            panel.makeKeyAndOrderFront(nil)
            panel.makeFirstResponder(nil)
            NSApp.activate(ignoringOtherApps: true)

            let initVel = max(-10, min(10, abs(velocity) * 2.5))

            if let layer = gridView.layer {
                let currentScale = (layer.presentation()?.value(forKeyPath: "transform.scale") as? CGFloat)
                    ?? (1.0 + 0.26 * pow(1.0 - currentVisibility, 1.35))
                layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
                layer.position = CGPoint(x: gridView.frame.midX, y: gridView.frame.midY)
                let spring = CASpringAnimation(keyPath: "transform.scale")
                spring.fromValue = currentScale
                spring.toValue = 1.0
                spring.initialVelocity = initVel
                spring.damping = 24
                spring.stiffness = 360
                spring.mass = 0.85
                spring.duration = spring.settlingDuration
                layer.transform = CATransform3DIdentity
                layer.add(spring, forKey: "commitScale")
            }

            if let sLayer = searchBar.layer {
                sLayer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
                sLayer.position = CGPoint(x: searchBar.frame.midX, y: searchBar.frame.midY)
                let sSpring = CASpringAnimation(keyPath: "transform.scale")
                sSpring.fromValue = (sLayer.presentation()?.value(forKeyPath: "transform.scale") as? CGFloat) ?? 1.04
                sSpring.toValue = 1.0
                sSpring.damping = 24
                sSpring.stiffness = 360
                sSpring.duration = sSpring.settlingDuration
                sLayer.transform = CATransform3DIdentity
                sLayer.add(sSpring, forKey: "commitSearchScale")
            }

            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.18
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                backdropView.animator().alphaValue = 1.0
                gridView.animator().alphaValue = 1.0
                searchBar.animator().alphaValue = 1.0
                pageDots.animator().alphaValue = 1.0
            }
        } else {
            let duration = max(0.10, min(0.18, 0.16 * max(0.3, currentVisibility)))
            dismiss(launchedApp: false, targetZoomOut: 1.24, duration: duration)
        }
    }

    func showOverlay() {
        guard let panel = window else { return }
        let front = NSWorkspace.shared.frontmostApplication
        if front?.bundleIdentifier != Bundle.main.bundleIdentifier {
            previousApp = front
        }

        savedPresentationOptions = NSApp.presentationOptions
        NSApp.presentationOptions = [.autoHideMenuBar]
        currentVisibility = 1.0

        backdropView.alphaValue = 0
        gridView.alphaValue = 0
        searchBar.alphaValue = 0
        pageDots.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(nil)
        NSApp.activate(ignoringOtherApps: true)

        if let layer = gridView.layer {
            layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            layer.position = CGPoint(x: gridView.frame.midX, y: gridView.frame.midY)
            let spring = CASpringAnimation(keyPath: "transform.scale")
            spring.fromValue = 1.18
            spring.toValue = 1.0
            spring.damping = 24
            spring.stiffness = 360
            spring.mass = 0.85
            spring.duration = spring.settlingDuration
            layer.transform = CATransform3DIdentity
            layer.add(spring, forKey: "openScale")
        }

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            backdropView.animator().alphaValue = 1.0
            gridView.animator().alphaValue = 1.0
            searchBar.animator().alphaValue = 1.0
            pageDots.animator().alphaValue = 1.0
        }
    }

    func dismiss(launchedApp: Bool, targetZoomOut: CGFloat = 1.18, duration: TimeInterval = 0.15) {
        guard !isClosing, let panel = window else { return }
        isClosing = true
        currentVisibility = 0.0

        folderModal?.commitRenameIfNeeded()

        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }

        if let layer = gridView.layer {
            layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            layer.position = CGPoint(x: gridView.frame.midX, y: gridView.frame.midY)
            let anim = CABasicAnimation(keyPath: "transform.scale")
            anim.fromValue = layer.presentation()?.value(forKeyPath: "transform.scale") ?? 1.0
            anim.toValue = targetZoomOut
            anim.duration = duration
            anim.timingFunction = CAMediaTimingFunction(name: .easeIn)
            layer.transform = CATransform3DMakeScale(targetZoomOut, targetZoomOut, 1.0)
            layer.add(anim, forKey: "closeScale")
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
            NSApp.presentationOptions = self.savedPresentationOptions
            self.backdropView.clearWallpaper()
            panel.orderOut(nil)
            panel.contentView = nil
            if !launchedApp, let prev = self.previousApp, !prev.isTerminated {
                prev.activate(options: [])
            }
            self.onDismissed?(launchedApp)
        })
    }

    func updateCatalog(_ newApps: [AppItem], settings updatedSettings: AppSettings? = nil) {
        if let updatedSettings {
            self.settings = updatedSettings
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

    private func openFolder(_ folder: FolderItem) {
        closeFolderModal()
        let appMap = Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0) })
        let folderApps = folder.appIDs.compactMap { appMap[$0] }

        let modal = FolderModalView(frame: rootContainer.bounds, folder: folder, apps: folderApps)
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

    private func closeFolderModal() {
        folderModal?.commitRenameIfNeeded()
        folderModal?.removeFromSuperview()
        folderModal = nil
    }

    private func handleEscape() {
        if folderModal != nil {
            closeFolderModal()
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

            if let modal = self.folderModal,
               let responder = self.window?.firstResponder as? NSTextView,
               responder.isDescendant(of: modal) {
                if event.keyCode == 53 {
                    self.closeFolderModal()
                    return nil
                }
                return event
            }

            switch event.keyCode {
            case 53:
                self.handleEscape()
                return nil
            case 36, 76:
                self.gridView.activateSelectedOrFirst()
                return nil
            case 123:
                if self.searchBar.query.isEmpty && event.modifierFlags.contains(.command) {
                    self.gridView.goToPage(self.gridView.currentPage - 1)
                } else if self.searchBar.query.isEmpty {
                    self.gridView.moveSelection(dx: -1, dy: 0)
                } else {
                    return event
                }
                return nil
            case 124:
                if self.searchBar.query.isEmpty && event.modifierFlags.contains(.command) {
                    self.gridView.goToPage(self.gridView.currentPage + 1)
                } else if self.searchBar.query.isEmpty {
                    self.gridView.moveSelection(dx: 1, dy: 0)
                } else {
                    return event
                }
                return nil
            case 125:
                self.gridView.moveSelection(dx: 0, dy: 1)
                return nil
            case 126:
                self.gridView.moveSelection(dx: 0, dy: -1)
                return nil
            default:
                break
            }

            if !event.modifierFlags.contains(.command),
               !event.modifierFlags.contains(.control),
               !event.modifierFlags.contains(.option),
               let chars = event.characters,
               !chars.isEmpty,
               chars.rangeOfCharacter(from: .controlCharacters) == nil {
                if !(self.window?.firstResponder is NSTextView) {
                    self.closeFolderModal()
                    self.searchBar.focusAndAppend(chars)
                    return nil
                }
            }

            return event
        }
    }
}
