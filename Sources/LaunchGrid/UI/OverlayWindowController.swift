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
    private let settings: AppSettings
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

    init(apps: [AppItem], layoutStore: LayoutStore, settings: AppSettings) {
        self.apps = apps
        self.layoutStore = layoutStore
        self.settings = settings
        self.gridView = PaginatedGridView(frame: .zero, layoutStore: layoutStore)

        let targetScreen = Self.screenUnderMouse()
        let frame = targetScreen.frame

        let panel = LaunchGridPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        // Sit just below the Dock so the Dock remains visible and interactive at the bottom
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

    private static func screenUnderMouse() -> NSScreen {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens[0]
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

        searchBar.translatesAutoresizingMaskIntoConstraints = false
        searchBar.onQueryChanged = { [weak self] q in
            guard let self else { return }
            self.gridView.reload(
                apps: self.apps,
                columns: self.settings.columns,
                rows: self.settings.rows,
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
                searchQuery: self.searchBar.query
            )
        }
        gridView.onLayoutMutated = { [weak self] in
            guard let self else { return }
            self.gridView.reload(
                apps: self.apps,
                columns: self.settings.columns,
                rows: self.settings.rows,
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

        // Leave generous room above the Dock so icons & dots sit cleanly like Apple Launchpad
        let dockHeight = max(0, screen.visibleFrame.minY - screen.frame.minY)
        let dotsBottomInset = max(24, dockHeight + 16)

        NSLayoutConstraint.activate([
            backdropView.leadingAnchor.constraint(equalTo: rootContainer.leadingAnchor),
            backdropView.trailingAnchor.constraint(equalTo: rootContainer.trailingAnchor),
            backdropView.topAnchor.constraint(equalTo: rootContainer.topAnchor),
            backdropView.bottomAnchor.constraint(equalTo: rootContainer.bottomAnchor),

            searchBar.topAnchor.constraint(equalTo: rootContainer.topAnchor, constant: 28),
            searchBar.centerXAnchor.constraint(equalTo: rootContainer.centerXAnchor),
            searchBar.widthAnchor.constraint(equalToConstant: 246),
            searchBar.heightAnchor.constraint(equalToConstant: 30),

            pageDots.bottomAnchor.constraint(equalTo: rootContainer.bottomAnchor, constant: -dotsBottomInset),
            pageDots.centerXAnchor.constraint(equalTo: rootContainer.centerXAnchor),
            pageDots.heightAnchor.constraint(equalToConstant: 14),

            gridView.topAnchor.constraint(equalTo: searchBar.bottomAnchor, constant: 14),
            gridView.bottomAnchor.constraint(equalTo: pageDots.topAnchor, constant: -12),
            gridView.leadingAnchor.constraint(equalTo: rootContainer.leadingAnchor),
            gridView.trailingAnchor.constraint(equalTo: rootContainer.trailingAnchor)
        ])

        gridView.reload(apps: apps, columns: settings.columns, rows: settings.rows, searchQuery: "")
    }

    func showOverlay() {
        guard let panel = window else { return }
        let front = NSWorkspace.shared.frontmostApplication
        if front?.bundleIdentifier != Bundle.main.bundleIdentifier {
            previousApp = front
        }

        savedPresentationOptions = NSApp.presentationOptions
        NSApp.presentationOptions = [.autoHideMenuBar]

        rootContainer.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        if let layer = rootContainer.layer {
            layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            layer.position = CGPoint(x: rootContainer.bounds.midX, y: rootContainer.bounds.midY)
            let spring = CASpringAnimation(keyPath: "transform.scale")
            spring.fromValue = 0.96
            spring.toValue = 1.0
            spring.damping = 24
            spring.stiffness = 380
            spring.mass = 0.8
            spring.duration = spring.settlingDuration
            layer.add(spring, forKey: "openScale")
        }

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.14
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            rootContainer.animator().alphaValue = 1.0
        }
    }

    func dismiss(launchedApp: Bool) {
        guard !isClosing, let panel = window else { return }
        isClosing = true

        folderModal?.commitRenameIfNeeded()

        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }

        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.11
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            rootContainer.animator().alphaValue = 0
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

    func updateCatalog(_ newApps: [AppItem]) {
        apps = newApps
        gridView.reload(
            apps: apps,
            columns: settings.columns,
            rows: settings.rows,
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
            case 53: // Escape
                self.handleEscape()
                return nil
            case 36, 76: // Return / Enter
                self.gridView.activateSelectedOrFirst()
                return nil
            case 123: // Left Arrow
                if self.searchBar.query.isEmpty && event.modifierFlags.contains(.command) {
                    self.gridView.goToPage(self.gridView.currentPage - 1)
                } else if self.searchBar.query.isEmpty {
                    self.gridView.moveSelection(dx: -1, dy: 0)
                } else {
                    return event
                }
                return nil
            case 124: // Right Arrow
                if self.searchBar.query.isEmpty && event.modifierFlags.contains(.command) {
                    self.gridView.goToPage(self.gridView.currentPage + 1)
                } else if self.searchBar.query.isEmpty {
                    self.gridView.moveSelection(dx: 1, dy: 0)
                } else {
                    return event
                }
                return nil
            case 125: // Down Arrow
                self.gridView.moveSelection(dx: 0, dy: 1)
                return nil
            case 126: // Up Arrow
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
