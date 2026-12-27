import AppKit
import CMultitouch

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private enum InteractiveGestureState {
        case none
        case opening
        case closing
    }

    private static let toggleNotificationName = Notification.Name("com.local.pinchpad.toggle")

    private var settings = AppSettings.load()
    private let scanner = AppScanner()
    private let layoutStore = LayoutStore()
    private let gestureManager = GestureManager()
    private let hotKeyManager = HotKeyManager()

    private var apps: [AppItem] = []
    private var overlayController: OverlayWindowController?
    private var settingsController: SettingsWindowController?
    private var interactiveState: InteractiveGestureState = .none
    private var warmPurgeWorkItem: DispatchWorkItem?
    private var deepIdlePurgeWorkItem: DispatchWorkItem?
    private var screenChangeWorkItem: DispatchWorkItem?
    private var catalogDirtyForWarmOverlay = false
    private var screenObserver: NSObjectProtocol?
    private var distributedToggleObserver: NSObjectProtocol?

    private var isOverlayVisible: Bool {
        overlayController?.isPresented == true
    }

    private var statusItem: NSStatusItem?
    private var openMenuItem: NSMenuItem?
    private var memoryMenuItem: NSMenuItem?
    private var gestureMenuItem: NSMenuItem?
    private var loginMenuItem: NSMenuItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let bundleID = Bundle.main.bundleIdentifier {
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .filter { $0 != NSRunningApplication.current && !$0.isTerminated }
            if !others.isEmpty {
                DistributedNotificationCenter.default().postNotificationName(
                    Self.toggleNotificationName,
                    object: nil,
                    userInfo: nil,
                    deliverImmediately: true
                )
                NSApp.terminate(nil)
                return
            }
        }

        NSApp.setActivationPolicy(.accessory)

        distributedToggleObserver = DistributedNotificationCenter.default().addObserver(
            forName: Self.toggleNotificationName,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.toggleOverlay()
        }

        refreshCatalog(isInitialLaunch: true)
        scanner.startWatching(
            scanHomeContainers: settings.scanHomeContainers,
            customFolders: settings.customFolders
        ) { [weak self] in
            self?.refreshCatalog()
        }

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.screenChangeWorkItem?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                if !self.isOverlayVisible {
                    self.purgeWarmOverlay()
                }
                WallpaperBackdropService.prewarm(for: NSScreen.screens)
            }
            self.screenChangeWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
        }

        setupMenuBar()
        setupGestures()
        updateGestureFilter()
        hotKeyManager.onTriggered = { [weak self] in
            self?.toggleOverlay()
        }
        hotKeyManager.register(settings.globalShortcut)
        LaunchAgentManager.setEnabled(settings.launchAtLogin)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        DispatchQueue.main.async { [weak self] in
            self?.toggleOverlay()
        }
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        screenChangeWorkItem?.cancel()
        screenChangeWorkItem = nil
        deepIdlePurgeWorkItem?.cancel()
        deepIdlePurgeWorkItem = nil
        if let distributedToggleObserver {
            DistributedNotificationCenter.default().removeObserver(distributedToggleObserver)
            self.distributedToggleObserver = nil
        }
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
            self.screenObserver = nil
        }
        purgeWarmOverlay()
        hotKeyManager.unregister()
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
        openMenuItem = openItem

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

        let updateItem = NSMenuItem(title: "Check for Updates…", action: #selector(menuCheckForUpdatesTapped), keyEquivalent: "")
        updateItem.target = self
        updateItem.image = NSImage(systemSymbolName: "arrow.down.circle", accessibilityDescription: nil)
        menu.addItem(updateItem)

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
        openMenuItem?.title = isOverlayVisible ? "Close PinchPad" : "Open PinchPad"
        let stateLabel = isOverlayVisible ? "Open" : "Idle"
        memoryMenuItem?.title = "Memory: \(MemoryMonitor.formattedFootprint()) (\(stateLabel))"
        gestureMenuItem?.title = gestureManager.currentStatus().displayText
        loginMenuItem?.state = settings.launchAtLogin ? .on : .off
    }

    private func updateGestureFilter() {
        if isOverlayVisible {
            let spreadClose = (settings.closeGestureMode == .spread)
            gestureManager.setFilter(allowPinchIn: !spreadClose, allowSpreadOut: spreadClose)
        } else {
            gestureManager.setFilter(allowPinchIn: true, allowSpreadOut: false)
        }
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
            if pinchIn && !isOverlayVisible {
                guard let (ctrl, screen) = obtainOverlayController() else { return }
                interactiveState = .opening
                ctrl.beginInteractiveOpen(screen: screen)
                updateGestureFilter()
            } else if isOverlayVisible {
                if settings.closeGestureMode == .spread && spreadOut {
                    interactiveState = .closing
                    overlayController?.beginInteractiveClose()
                } else if settings.closeGestureMode == .pinchAgain && pinchIn {
                    interactiveState = .closing
                    overlayController?.beginInteractiveClose()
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

    private func obtainOverlayController() -> (OverlayWindowController, NSScreen)? {
        warmPurgeWorkItem?.cancel()
        warmPurgeWorkItem = nil
        deepIdlePurgeWorkItem?.cancel()
        deepIdlePurgeWorkItem = nil

        guard let metrics = OverlayWindowController.currentScreenMetrics() else {
            return nil
        }

        if let existing = overlayController,
           existing.screenNumber == metrics.number,
           existing.screenVisibleFrame == metrics.visibleFrame {
            if catalogDirtyForWarmOverlay {
                existing.updateCatalog(apps, settings: settings)
                catalogDirtyForWarmOverlay = false
            }
            return (existing, metrics.screen)
        }

        overlayController?.teardown()
        overlayController = nil
        catalogDirtyForWarmOverlay = false

        guard let created = makeOverlayController() else {
            return nil
        }
        overlayController = created
        return (created, metrics.screen)
    }

    private func purgeWarmOverlay() {
        warmPurgeWorkItem?.cancel()
        warmPurgeWorkItem = nil
        let hadOverlay = (overlayController != nil)
        overlayController?.teardown()
        overlayController = nil
        catalogDirtyForWarmOverlay = false
        if hadOverlay {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                MemoryMonitor.reclaimFreedMemory()
            }
        }
    }

    private func makeOverlayController() -> OverlayWindowController? {
        guard let controller = OverlayWindowController(apps: apps, layoutStore: layoutStore, settings: settings) else {
            return nil
        }
        controller.onDismissed = { [weak self] _ in
            guard let self else { return }
            self.interactiveState = .none
            self.updateGestureFilter()
            let currentApps = self.currentPageApps()
            IconCache.shared.trimMemoryCache(keeping: currentApps)
            if let firstApp = currentApps.first, IconCache.shared.cachedIcon(for: firstApp) == nil {
                IconCache.shared.prewarmMemory(for: currentApps)
            }

            self.warmPurgeWorkItem?.cancel()
            let warmWork = DispatchWorkItem { [weak self] in
                guard let self, !self.isOverlayVisible else { return }
                self.purgeWarmOverlay()
            }
            self.warmPurgeWorkItem = warmWork
            DispatchQueue.main.asyncAfter(deadline: .now() + 60.0, execute: warmWork)

            self.deepIdlePurgeWorkItem?.cancel()
            let deepWork = DispatchWorkItem { [weak self] in
                guard let self, !self.isOverlayVisible else { return }
                IconCache.shared.purgeMemoryCache()
                WallpaperBackdropService.purgeCache()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    MemoryMonitor.reclaimFreedMemory()
                }
            }
            self.deepIdlePurgeWorkItem = deepWork
            DispatchQueue.main.asyncAfter(deadline: .now() + 300.0, execute: deepWork)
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

    private func refreshCatalog(isInitialLaunch: Bool = false) {
        scanner.scanAsync(
            scanHomeContainers: settings.scanHomeContainers,
            customFolders: settings.customFolders
        ) { [weak self] scanned in
            guard let self else { return }
            self.apps = scanned
            self.layoutStore.reconcile(with: scanned, pageCapacity: self.settings.pageCapacity)
            if self.isOverlayVisible {
                self.overlayController?.updateCatalog(scanned, settings: self.settings)
                self.catalogDirtyForWarmOverlay = false
            } else if self.overlayController != nil {
                self.catalogDirtyForWarmOverlay = true
            }

            if isInitialLaunch {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                    guard let self else { return }
                    IconCache.shared.prewarmMemory(for: self.currentPageApps())
                    WallpaperBackdropService.prewarm(for: NSScreen.screens)
                }
            }
        }
    }

    func toggleOverlay() {
        if isOverlayVisible {
            closeOverlay(launchedApp: false)
        } else {
            openOverlay()
        }
    }

    func openOverlay() {
        guard !isOverlayVisible, let (controller, screen) = obtainOverlayController() else { return }
        controller.showOverlay(screen: screen)
        updateGestureFilter()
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

    @objc private func menuCheckForUpdatesTapped() {
        let currentVersion = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.1.0"
        UpdateChecker.checkForUpdates(currentVersion: currentVersion)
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
                let displayModeChanged = (updated.hideMenuBarAndDock != self.settings.hideMenuBarAndDock)
                let inputChanged = (updated.searchArrowKeyMode != self.settings.searchArrowKeyMode || updated.verticalScrollPageMode != self.settings.verticalScrollPageMode)
                let sourcesChanged = (updated.scanHomeContainers != self.settings.scanHomeContainers || updated.customFolders != self.settings.customFolders)
                let pinchChanged = (updated.enableTrackpadPinch != self.settings.enableTrackpadPinch)
                let closeModeChanged = (updated.closeGestureMode != self.settings.closeGestureMode)
                let shortcutChanged = (updated.globalShortcut != self.settings.globalShortcut)
                let loginChanged = (updated.launchAtLogin != self.settings.launchAtLogin)

                self.settings = updated
                self.settings.save()

                if gridChanged {
                    self.layoutStore.reflow(pageCapacity: updated.pageCapacity)
                }
                if displayModeChanged {
                    let wasVisible = self.isOverlayVisible
                    self.purgeWarmOverlay()
                    if wasVisible {
                        self.openOverlay()
                    }
                }
                if sourcesChanged {
                    self.scanner.startWatching(
                        scanHomeContainers: updated.scanHomeContainers,
                        customFolders: updated.customFolders
                    ) { [weak self] in
                        self?.refreshCatalog()
                    }
                    self.refreshCatalog()
                } else if !displayModeChanged && (gridChanged || iconScaleChanged) {
                    if self.isOverlayVisible {
                        self.overlayController?.updateCatalog(self.apps, settings: self.settings)
                    } else if self.overlayController != nil {
                        self.catalogDirtyForWarmOverlay = true
                    }
                } else if !displayModeChanged && inputChanged {
                    self.overlayController?.updateInputSettings(self.settings)
                }

                if closeModeChanged {
                    self.updateGestureFilter()
                }

                if shortcutChanged {
                    self.hotKeyManager.register(updated.globalShortcut)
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

            ctrl.onUnhideAllApps = { [weak self] appIDs in
                guard let self else { return }
                self.layoutStore.unhideApps(appIDs, pageCapacity: self.settings.pageCapacity)
                self.refreshCatalog()
            }

            ctrl.onSortLayout = { [weak self] option in
                guard let self else { return }
                self.layoutStore.sortLayout(by: option, apps: self.apps, pageCapacity: self.settings.pageCapacity)
                if self.isOverlayVisible {
                    self.overlayController?.updateCatalog(self.apps, settings: self.settings)
                } else if self.overlayController != nil {
                    self.catalogDirtyForWarmOverlay = true
                }
            }

            ctrl.onAutoOrganize = { [weak self] in
                guard let self else { return }
                self.layoutStore.autoOrganizeByCategory(apps: self.apps, pageCapacity: self.settings.pageCapacity)
                if self.isOverlayVisible {
                    self.overlayController?.updateCatalog(self.apps, settings: self.settings)
                } else if self.overlayController != nil {
                    self.catalogDirtyForWarmOverlay = true
                }
            }

            ctrl.onResetLayout = { [weak self] in
                guard let self else { return }
                self.layoutStore.resetLayout(with: self.apps, pageCapacity: self.settings.pageCapacity)
                if self.isOverlayVisible {
                    self.overlayController?.updateCatalog(self.apps, settings: self.settings)
                } else if self.overlayController != nil {
                    self.catalogDirtyForWarmOverlay = true
                }
            }

            ctrl.onShortcutRecordingChanged = { [weak self] recording in
                guard let self else { return }
                if recording {
                    self.hotKeyManager.unregister()
                } else {
                    self.hotKeyManager.register(self.settings.globalShortcut)
                }
            }

            ctrl.onClosed = { [weak self] in
                self?.settingsController = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                    MemoryMonitor.reclaimFreedMemory()
                }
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
