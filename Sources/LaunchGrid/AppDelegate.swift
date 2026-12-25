import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var settings = AppSettings.load()
    private let scanner = AppScanner()
    private let layoutStore = LayoutStore()
    private let gestureManager = GestureManager()

    private var apps: [AppItem] = []
    private var overlayController: OverlayWindowController?
    private var settingsController: SettingsWindowController?

    private var statusItem: NSStatusItem?
    private var memoryMenuItem: NSMenuItem?
    private var gestureMenuItem: NSMenuItem?
    private var loginMenuItem: NSMenuItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)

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
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        toggleOverlay()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        gestureManager.stop()
        scanner.stopWatching()
    }

    private func setupMenuBar() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let btn = item.button {
            let symbol = NSImage(systemSymbolName: "square.grid.3x3.fill", accessibilityDescription: "LaunchGrid")
            symbol?.isTemplate = true
            btn.image = symbol
        }

        let menu = NSMenu()
        menu.delegate = self

        let openItem = NSMenuItem(title: "Open LaunchGrid", action: #selector(menuOpenTapped), keyEquivalent: "")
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

        let quitItem = NSMenuItem(title: "Quit LaunchGrid", action: #selector(menuQuitTapped), keyEquivalent: "q")
        quitItem.target = self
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
        gestureManager.onPinchIn = { [weak self] in
            self?.openOverlay()
        }
        gestureManager.onSpreadOut = { [weak self] in
            self?.closeOverlay(launchedApp: false)
        }
        if settings.enableTrackpadPinch {
            gestureManager.start(sensitivity: settings.pinchSensitivity)
        }
    }

    private func refreshCatalog() {
        apps = scanner.scan(
            scanHomeContainers: settings.scanHomeContainers,
            customFolders: settings.customFolders
        )
        layoutStore.reconcile(with: apps, pageCapacity: settings.pageCapacity)
        overlayController?.updateCatalog(apps)
    }

    func toggleOverlay() {
        if overlayController != nil {
            closeOverlay(launchedApp: false)
        } else {
            openOverlay()
        }
    }

    func openOverlay() {
        guard overlayController == nil else { return }
        let controller = OverlayWindowController(apps: apps, layoutStore: layoutStore, settings: settings)
        controller.onDismissed = { [weak self] _ in
            guard let self else { return }
            self.overlayController = nil
            IconCache.shared.purgeMemoryCache()
        }
        controller.onHideApp = { [weak self] _ in
            self?.refreshCatalog()
        }
        controller.onRefreshRequested = { [weak self] in
            self?.refreshCatalog()
        }
        overlayController = controller
        controller.showOverlay()
    }

    func closeOverlay(launchedApp: Bool) {
        overlayController?.dismiss(launchedApp: launchedApp)
    }

    @objc private func menuOpenTapped() {
        toggleOverlay()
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
        if let existing = settingsController {
            existing.showWindow(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let appMap = Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0) })
        let hidden = layoutStore.state.hiddenAppIDs.compactMap { appMap[$0] }
        let ctrl = SettingsWindowController(settings: settings, hiddenApps: hidden)

        ctrl.onSettingsChanged = { [weak self] updated in
            guard let self else { return }
            let gridChanged = (updated.columns != self.settings.columns || updated.rows != self.settings.rows)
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
            } else if gridChanged {
                self.overlayController?.updateCatalog(self.apps)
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

        ctrl.onResetLayout = { [weak self] in
            guard let self else { return }
            self.layoutStore.resetLayout(with: self.apps, pageCapacity: self.settings.pageCapacity)
            self.overlayController?.updateCatalog(self.apps)
        }

        ctrl.onClosed = { [weak self] in
            self?.settingsController = nil
        }

        settingsController = ctrl
        ctrl.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func menuQuitTapped() {
        NSApp.terminate(nil)
    }
}
