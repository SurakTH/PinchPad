import AppKit
import CMultitouch

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private enum InteractiveGestureState {
        case none
        case opening
        case closing
    }

    private var settings = AppSettings.load()
    private let scanner = AppScanner()
    private let layoutStore = LayoutStore()
    private let gestureManager = GestureManager()

    private var apps: [AppItem] = []
    private var overlayController: OverlayWindowController?
    private var settingsController: SettingsWindowController?
    private var interactiveState: InteractiveGestureState = .none

    private var statusItem: NSStatusItem?
    private var memoryMenuItem: NSMenuItem?
    private var gestureMenuItem: NSMenuItem?
    private var loginMenuItem: NSMenuItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        refreshCatalog()
        scanner.startWatching(
            scanHomeContainers: settings.scanHomeContainers,
            customFolders: settings.customFolders
        ) { [weak self] in
            self?.refreshCatalog()
        }

        setupMenuBar()
        setupGestures()
        LaunchAgentManager.setEnabled(settings.launchAtLogin)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self else { return }
            IconCache.shared.prewarmMemory(for: self.currentPageApps())
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        DispatchQueue.main.async { [weak self] in
            self?.toggleOverlay()
        }
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        gestureManager.stop()
        scanner.stopWatching()
    }

    private func setupMenuBar() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let btn = item.button {
            let symbol = NSImage(systemSymbolName: "square.grid.3x3.fill", accessibilityDescription: "PinchPad")
            symbol?.isTemplate = true
            btn.image = symbol
        }

        let menu = NSMenu()
        menu.delegate = self

        let openItem = NSMenuItem(title: "Open PinchPad", action: #selector(menuOpenTapped), keyEquivalent: "")
        openItem.target = self
        openItem.image = NSImage(systemSymbolName: "square.grid.3x3", accessibilityDescription: nil)
        menu.addItem(openItem)

        menu.addItem(.separator())

        let memItem = NSMenuItem(title: "Memory: —", action: nil, keyEquivalent: "")
        memItem.isEnabled = false
        memItem.image = NSImage(systemSymbolName: "memorychip", accessibilityDescription: nil)
        menu.addItem(memItem)
        memoryMenuItem = memItem

        let gestItem = NSMenuItem(title: "Trackpad Pinch: —", action: #selector(menuOpenPrivacy), keyEquivalent: "")
        gestItem.target = self
        gestItem.image = NSImage(systemSymbolName: "hand.pinch", accessibilityDescription: nil)
        menu.addItem(gestItem)
        gestureMenuItem = gestItem

        menu.addItem(.separator())

        let refreshItem = NSMenuItem(title: "Refresh App List", action: #selector(menuRefreshTapped), keyEquivalent: "r")
        refreshItem.target = self
        refreshItem.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: nil)
        menu.addItem(refreshItem)

        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(menuSettingsTapped), keyEquivalent: ",")
        settingsItem.target = self
        settingsItem.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)
        menu.addItem(settingsItem)

        let loginItem = NSMenuItem(title: "Launch at Login", action: #selector(menuToggleLogin), keyEquivalent: "")
        loginItem.target = self
        loginItem.state = settings.launchAtLogin ? .on : .off
        menu.addItem(loginItem)
        loginMenuItem = loginItem

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit PinchPad", action: #selector(menuQuitTapped), keyEquivalent: "q")
        quitItem.target = self
        quitItem.image = NSImage(systemSymbolName: "power", accessibilityDescription: nil)
        menu.addItem(quitItem)

        item.menu = menu
        statusItem = item
    }

    func menuWillOpen(_ menu: NSMenu) {
        let stateLabel = (overlayController == nil) ? "Idle" : "Open"
        memoryMenuItem?.title = "Memory: \(MemoryMonitor.formattedFootprint()) (\(stateLabel))"
        gestureMenuItem?.title = gestureManager.currentStatus().displayText
        loginMenuItem?.state = settings.launchAtLogin ? .on : .off
    }

    private func setupGestures() {
        gestureManager.onGestureUpdate = { [weak self] direction, progress in
            self?.handleInteractiveUpdate(direction: direction, progress: progress)
        }
        gestureManager.onGestureEnd = { [weak self] direction, progress, velocity in
            self?.handleInteractiveEnd(direction: direction, progress: progress, velocity: velocity)
        }
        if settings.enableTrackpadPinch {
            gestureManager.start(sensitivity: settings.pinchSensitivity)
        }
    }

    private func handleInteractiveUpdate(direction: Int, progress: CGFloat) {
        let pinchIn = (direction == Int(LG_GESTURE_DIR_PINCH_IN.rawValue))
        let spreadOut = (direction == Int(LG_GESTURE_DIR_SPREAD_OUT.rawValue))

        if interactiveState == .none {
            if pinchIn && overlayController == nil {
                guard let ctrl = makeOverlayController() else { return }
                interactiveState = .opening
                overlayController = ctrl
                ctrl.beginInteractiveOpen()
            } else if overlayController != nil {
                if settings.closeGestureMode == .spread && spreadOut {
                    interactiveState = .closing
                } else if settings.closeGestureMode == .pinchAgain && pinchIn {
                    interactiveState = .closing
                }
            }
        }

        switch interactiveState {
        case .opening:
            let vis = pinchIn ? progress : max(0, 1 - progress)
            overlayController?.applyInteractiveProgress(vis)
        case .closing:
            let closingActive = (settings.closeGestureMode == .spread) ? spreadOut : pinchIn
            let vis = closingActive ? max(0, 1 - min(1, progress)) : min(1, progress)
            overlayController?.applyInteractiveProgress(vis)
        case .none:
            break
        }
    }

    private func handleInteractiveEnd(direction: Int, progress: CGFloat, velocity: CGFloat) {
        defer { interactiveState = .none }
        guard let ctrl = overlayController else { return }

        switch interactiveState {
        case .opening:
            let shouldOpen = (progress >= 0.35) || (velocity >= 1.2 && progress >= 0.14)
            ctrl.finishInteractive(commitOpen: shouldOpen, velocity: velocity)
        case .closing:
            let shouldClose = (progress >= 0.35) || (velocity >= 1.2 && progress >= 0.14)
            ctrl.finishInteractive(commitOpen: !shouldClose, velocity: velocity)
        case .none:
            break
        }
    }

    private func makeOverlayController() -> OverlayWindowController? {
        guard let controller = OverlayWindowController(apps: apps, layoutStore: layoutStore, settings: settings) else {
            return nil
        }
        controller.onDismissed = { [weak self] _ in
            guard let self else { return }
            self.overlayController = nil
            self.interactiveState = .none
            IconCache.shared.trimMemoryCache(keeping: self.currentPageApps())
        }
        controller.onHideApp = { [weak self] _ in
            self?.refreshCatalog()
        }
        controller.onRefreshRequested = { [weak self] in
            self?.refreshCatalog()
        }
        return controller
    }

    private func currentPageApps() -> [AppItem] {
        let pages = layoutStore.state.pages
        guard !pages.isEmpty else { return [] }
        let pageIdx = max(0, min(layoutStore.state.lastPageIndex, pages.count - 1))
        let appMap = Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0) })
        var result: [AppItem] = []
        for entry in pages[pageIdx].entries {
            switch entry {
            case .app(let appID):
                if let app = appMap[appID] {
                    result.append(app)
                }
            case .folder(let folder):
                for appID in folder.appIDs.prefix(9) {
                    if let app = appMap[appID] {
                        result.append(app)
                    }
                }
            }
        }
        return result
    }

    private func refreshCatalog() {
        apps = scanner.scan(
            scanHomeContainers: settings.scanHomeContainers,
            customFolders: settings.customFolders
        )
        layoutStore.reconcile(with: apps, pageCapacity: settings.pageCapacity)
        overlayController?.updateCatalog(apps, settings: settings)
    }

    func toggleOverlay() {
        if overlayController != nil {
            closeOverlay(launchedApp: false)
        } else {
            openOverlay()
        }
    }

    func openOverlay() {
        guard overlayController == nil, let controller = makeOverlayController() else { return }
        overlayController = controller
        controller.showOverlay()
    }

    func closeOverlay(launchedApp: Bool) {
        overlayController?.dismiss(launchedApp: launchedApp)
    }

    @objc private func menuOpenTapped() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.toggleOverlay()
        }
    }

    @objc private func menuOpenPrivacy() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func menuRefreshTapped() {
        refreshCatalog()
    }

    @objc private func menuToggleLogin() {
        settings.launchAtLogin.toggle()
        settings.save()
        LaunchAgentManager.setEnabled(settings.launchAtLogin)
        loginMenuItem?.state = settings.launchAtLogin ? .on : .off
    }

    @objc private func menuSettingsTapped() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self else { return }
            if let existing = self.settingsController {
                existing.window?.orderFrontRegardless()
                existing.showWindow(nil)
                NSApp.activate(ignoringOtherApps: true)
                return
            }

            let appMap = Dictionary(uniqueKeysWithValues: self.apps.map { ($0.id, $0) })
            let hidden = self.layoutStore.state.hiddenAppIDs.compactMap { appMap[$0] }
            let ctrl = SettingsWindowController(settings: self.settings, hiddenApps: hidden)

            ctrl.onSettingsChanged = { [weak self] updated in
                guard let self else { return }
                let gridChanged = (updated.columns != self.settings.columns || updated.rows != self.settings.rows)
                let iconScaleChanged = (abs(updated.iconScale - self.settings.iconScale) > 0.001)
                let sourcesChanged = (updated.scanHomeContainers != self.settings.scanHomeContainers || updated.customFolders != self.settings.customFolders)
                let pinchChanged = (updated.enableTrackpadPinch != self.settings.enableTrackpadPinch)
                let loginChanged = (updated.launchAtLogin != self.settings.launchAtLogin)

                self.settings = updated
                self.settings.save()

                if gridChanged {
                    self.layoutStore.reflow(pageCapacity: updated.pageCapacity)
                }
                if sourcesChanged {
                    self.scanner.startWatching(
                        scanHomeContainers: updated.scanHomeContainers,
                        customFolders: updated.customFolders
                    ) { [weak self] in
                        self?.refreshCatalog()
                    }
                    self.refreshCatalog()
                } else if gridChanged || iconScaleChanged {
                    self.overlayController?.updateCatalog(self.apps, settings: self.settings)
                }

                if pinchChanged {
                    if updated.enableTrackpadPinch {
                        self.gestureManager.start(sensitivity: updated.pinchSensitivity)
                    } else {
                        self.gestureManager.stop()
                    }
                } else {
                    self.gestureManager.updateSensitivity(updated.pinchSensitivity)
                }

                if loginChanged {
                    LaunchAgentManager.setEnabled(updated.launchAtLogin)
                }
            }

            ctrl.onUnhideApp = { [weak self] appID in
                guard let self else { return }
                self.layoutStore.unhideApp(appID: appID, pageCapacity: self.settings.pageCapacity)
                self.refreshCatalog()
            }

            ctrl.onSortLayout = { [weak self] option in
                guard let self else { return }
                self.layoutStore.sortLayout(by: option, apps: self.apps, pageCapacity: self.settings.pageCapacity)
                self.overlayController?.updateCatalog(self.apps, settings: self.settings)
            }

            ctrl.onAutoOrganize = { [weak self] in
                guard let self else { return }
                self.layoutStore.autoOrganizeByCategory(apps: self.apps, pageCapacity: self.settings.pageCapacity)
                self.overlayController?.updateCatalog(self.apps, settings: self.settings)
            }

            ctrl.onResetLayout = { [weak self] in
                guard let self else { return }
                self.layoutStore.resetLayout(with: self.apps, pageCapacity: self.settings.pageCapacity)
                self.overlayController?.updateCatalog(self.apps, settings: self.settings)
            }

            ctrl.onClosed = { [weak self] in
                self?.settingsController = nil
            }

            self.settingsController = ctrl
            ctrl.window?.orderFrontRegardless()
            ctrl.showWindow(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    @objc private func menuQuitTapped() {
        NSApp.terminate(nil)
    }
}
