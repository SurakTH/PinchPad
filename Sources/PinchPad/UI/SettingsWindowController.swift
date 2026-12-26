import AppKit

private final class FlippedSettingsDocumentView: NSView {
    override var isFlipped: Bool { true }
}

final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    var onSettingsChanged: ((AppSettings) -> Void)?
    var onSortLayout: ((LayoutStore.SortOption) -> Void)?
    var onAutoOrganize: (() -> Void)?
    var onResetLayout: (() -> Void)?
    var onUnhideApp: ((String) -> Void)?
    var onUnhideAllApps: (([String]) -> Void)?
    var onShortcutRecordingChanged: ((Bool) -> Void)?
    var onClosed: (() -> Void)?

    private var settings: AppSettings
    private let hiddenApps: [AppItem]

    private let columnsValueLabel = NSTextField(labelWithString: "")
    private let rowsValueLabel = NSTextField(labelWithString: "")
    private let columnsStepper = NSStepper()
    private let rowsStepper = NSStepper()
    private let iconSizeLabel = NSTextField(labelWithString: "")
    private let iconSizeSlider = NSSlider(value: 1.0, minValue: 0.85, maxValue: 1.20, target: nil, action: nil)
    private let hideMenuBarAndDockCheckbox = NSButton(checkboxWithTitle: "Hide Menu Bar & Dock when PinchPad is open (Full-Screen Cover)", target: nil, action: nil)
    private let sortPopup = NSPopUpButton()
    private let pinchCheckbox = NSButton(checkboxWithTitle: "Enable 4-finger trackpad pinch gesture", target: nil, action: nil)
    private let closeGesturePopup = NSPopUpButton()
    private let sensitivitySlider = NSSlider(value: 0.22, minValue: 0.12, maxValue: 0.36, target: nil, action: nil)
    private let searchArrowPopup = NSPopUpButton()
    private let verticalScrollPopup = NSPopUpButton()
    private let shortcutRecordButton = NSButton(title: "", target: nil, action: nil)
    private let shortcutClearButton = NSButton(title: "Clear", target: nil, action: nil)
    private var isRecordingShortcut = false
    private var shortcutKeyMonitor: Any?
    private let containersCheckbox = NSButton(checkboxWithTitle: "Scan Home container app folders (~/Library/Containers/*/Applications)", target: nil, action: nil)
    private let launchAtLoginCheckbox = NSButton(checkboxWithTitle: "Launch at Login", target: nil, action: nil)
    private let customFoldersStack = NSStackView()
    private let hiddenStack = NSStackView()
    private var hiddenRestoreButtons: [NSButton] = []

    init(settings: AppSettings, hiddenApps: [AppItem]) {
        self.settings = settings
        self.hiddenApps = hiddenApps

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 540, height: 640),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "PinchPad Settings"
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.center()
        window.isReleasedWhenClosed = false

        super.init(window: window)
        window.delegate = self
        setupUI()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        stopRecordingShortcut()
    }

    private func setupUI() {
        guard let contentView = window?.contentView else { return }

        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(scrollView)

        let docView = FlippedSettingsDocumentView()
        docView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.documentView = docView

        let root = NSStackView()
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 13
        root.edgeInsets = NSEdgeInsets(top: 20, left: 24, bottom: 20, right: 24)
        root.translatesAutoresizingMaskIntoConstraints = false
        docView.addSubview(root)

        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: contentView.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),

            docView.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor),

            root.leadingAnchor.constraint(equalTo: docView.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: docView.trailingAnchor),
            root.topAnchor.constraint(equalTo: docView.topAnchor),
            root.bottomAnchor.constraint(equalTo: docView.bottomAnchor)
        ])

        // Grid section
        let gridHeader = NSTextField(labelWithString: "Grid Layout & Appearance")
        gridHeader.font = .systemFont(ofSize: 13, weight: .semibold)
        root.addArrangedSubview(gridHeader)

        let gridRow = NSStackView()
        gridRow.orientation = .horizontal
        gridRow.spacing = 16

        columnsStepper.minValue = 5
        columnsStepper.maxValue = 10
        columnsStepper.integerValue = settings.columns
        columnsStepper.target = self
        columnsStepper.action = #selector(gridChanged)

        rowsStepper.minValue = 4
        rowsStepper.maxValue = 7
        rowsStepper.integerValue = settings.rows
        rowsStepper.target = self
        rowsStepper.action = #selector(gridChanged)

        updateGridLabels()
        gridRow.addArrangedSubview(columnsValueLabel)
        gridRow.addArrangedSubview(columnsStepper)
        gridRow.addArrangedSubview(rowsValueLabel)
        gridRow.addArrangedSubview(rowsStepper)
        root.addArrangedSubview(gridRow)

        let iconSizeRow = NSStackView()
        iconSizeRow.orientation = .horizontal
        iconSizeRow.spacing = 10
        iconSizeSlider.doubleValue = settings.iconScale
        iconSizeSlider.target = self
        iconSizeSlider.action = #selector(iconSizeChanged)
        iconSizeSlider.translatesAutoresizingMaskIntoConstraints = false
        iconSizeSlider.widthAnchor.constraint(equalToConstant: 200).isActive = true
        updateIconSizeLabel()
        iconSizeRow.addArrangedSubview(iconSizeLabel)
        iconSizeRow.addArrangedSubview(iconSizeSlider)
        root.addArrangedSubview(iconSizeRow)

        hideMenuBarAndDockCheckbox.state = settings.hideMenuBarAndDock ? .on : .off
        hideMenuBarAndDockCheckbox.target = self
        hideMenuBarAndDockCheckbox.action = #selector(toggleChanged)
        root.addArrangedSubview(hideMenuBarAndDockCheckbox)

        root.addArrangedSubview(makeSeparator())

        // Sort & Organize section
        let sortHeader = NSTextField(labelWithString: "Sort & Organize")
        sortHeader.font = .systemFont(ofSize: 13, weight: .semibold)
        root.addArrangedSubview(sortHeader)

        let sortRow = NSStackView()
        sortRow.orientation = .horizontal
        sortRow.spacing = 10
        for opt in LayoutStore.SortOption.allCases {
            sortPopup.addItem(withTitle: opt.rawValue)
        }
        let sortNowBtn = NSButton(title: "Sort Now", target: self, action: #selector(sortNowTapped))
        sortRow.addArrangedSubview(sortPopup)
        sortRow.addArrangedSubview(sortNowBtn)
        root.addArrangedSubview(sortRow)

        let orgRow = NSStackView()
        orgRow.orientation = .horizontal
        orgRow.spacing = 10
        let autoOrgBtn = NSButton(title: "Auto-Organize into Folders", target: self, action: #selector(autoOrganizeTapped))
        let resetBtn = NSButton(title: "Reset Layout to Default", target: self, action: #selector(resetTapped))
        orgRow.addArrangedSubview(autoOrgBtn)
        orgRow.addArrangedSubview(resetBtn)
        root.addArrangedSubview(orgRow)

        let sortNote = NSTextField(labelWithString: "Sort Now preserves your existing folders and sorts apps inside them as well.")
        sortNote.font = .systemFont(ofSize: 11)
        sortNote.textColor = .secondaryLabelColor
        root.addArrangedSubview(sortNote)

        root.addArrangedSubview(makeSeparator())

        // Gesture & Navigation section
        let gestureHeader = NSTextField(labelWithString: "Trackpad, Mouse & Keyboard")
        gestureHeader.font = .systemFont(ofSize: 13, weight: .semibold)
        root.addArrangedSubview(gestureHeader)

        pinchCheckbox.state = settings.enableTrackpadPinch ? .on : .off
        pinchCheckbox.target = self
        pinchCheckbox.action = #selector(toggleChanged)
        root.addArrangedSubview(pinchCheckbox)

        let closeRow = NSStackView()
        closeRow.orientation = .horizontal
        closeRow.spacing = 10
        let closeLabel = NSTextField(labelWithString: "Close Gesture:")
        closeLabel.font = .systemFont(ofSize: 12)
        for mode in AppSettings.CloseGestureMode.allCases {
            closeGesturePopup.addItem(withTitle: mode.rawValue)
        }
        if let idx = AppSettings.CloseGestureMode.allCases.firstIndex(of: settings.closeGestureMode) {
            closeGesturePopup.selectItem(at: idx)
        }
        closeGesturePopup.target = self
        closeGesturePopup.action = #selector(toggleChanged)
        closeRow.addArrangedSubview(closeLabel)
        closeRow.addArrangedSubview(closeGesturePopup)
        root.addArrangedSubview(closeRow)

        let sensRow = NSStackView()
        sensRow.orientation = .horizontal
        sensRow.spacing = 10
        let sensLabel = NSTextField(labelWithString: "Pinch Sensitivity:")
        sensLabel.font = .systemFont(ofSize: 12)
        sensitivitySlider.doubleValue = Double(0.48 - settings.pinchSensitivity)
        sensitivitySlider.target = self
        sensitivitySlider.action = #selector(sliderChanged)
        sensitivitySlider.translatesAutoresizingMaskIntoConstraints = false
        sensitivitySlider.widthAnchor.constraint(equalToConstant: 180).isActive = true
        sensRow.addArrangedSubview(sensLabel)
        sensRow.addArrangedSubview(sensitivitySlider)
        root.addArrangedSubview(sensRow)

        let searchArrowRow = NSStackView()
        searchArrowRow.orientation = .horizontal
        searchArrowRow.spacing = 10
        let searchArrowLabel = NSTextField(labelWithString: "Search ← / → Keys:")
        searchArrowLabel.font = .systemFont(ofSize: 12)
        for mode in AppSettings.SearchArrowKeyMode.allCases {
            searchArrowPopup.addItem(withTitle: mode.rawValue)
        }
        if let idx = AppSettings.SearchArrowKeyMode.allCases.firstIndex(of: settings.searchArrowKeyMode) {
            searchArrowPopup.selectItem(at: idx)
        }
        searchArrowPopup.target = self
        searchArrowPopup.action = #selector(toggleChanged)
        searchArrowRow.addArrangedSubview(searchArrowLabel)
        searchArrowRow.addArrangedSubview(searchArrowPopup)
        root.addArrangedSubview(searchArrowRow)

        let verticalScrollRow = NSStackView()
        verticalScrollRow.orientation = .horizontal
        verticalScrollRow.spacing = 10
        let verticalScrollLabel = NSTextField(labelWithString: "Vertical Scroll Pages:")
        verticalScrollLabel.font = .systemFont(ofSize: 12)
        for mode in AppSettings.VerticalScrollPageMode.allCases {
            verticalScrollPopup.addItem(withTitle: mode.rawValue)
        }
        if let idx = AppSettings.VerticalScrollPageMode.allCases.firstIndex(of: settings.verticalScrollPageMode) {
            verticalScrollPopup.selectItem(at: idx)
        }
        verticalScrollPopup.target = self
        verticalScrollPopup.action = #selector(toggleChanged)
        verticalScrollRow.addArrangedSubview(verticalScrollLabel)
        verticalScrollRow.addArrangedSubview(verticalScrollPopup)
        root.addArrangedSubview(verticalScrollRow)

        let shortcutRow = NSStackView()
        shortcutRow.orientation = .horizontal
        shortcutRow.spacing = 10
        let shortcutLabel = NSTextField(labelWithString: "Global Shortcut:")
        shortcutLabel.font = .systemFont(ofSize: 12)
        shortcutRecordButton.target = self
        shortcutRecordButton.action = #selector(recordShortcutTapped)
        shortcutClearButton.target = self
        shortcutClearButton.action = #selector(clearShortcutTapped)
        refreshShortcutUI()
        shortcutRow.addArrangedSubview(shortcutLabel)
        shortcutRow.addArrangedSubview(shortcutRecordButton)
        shortcutRow.addArrangedSubview(shortcutClearButton)
        root.addArrangedSubview(shortcutRow)

        let gestureButtonsRow = NSStackView()
        gestureButtonsRow.orientation = .horizontal
        gestureButtonsRow.spacing = 10
        let trackpadBtn = NSButton(title: "Open Trackpad Settings…", target: self, action: #selector(openTrackpadSettings))
        let permBtn = NSButton(title: "Privacy & Security…", target: self, action: #selector(openPrivacySettings))
        gestureButtonsRow.addArrangedSubview(trackpadBtn)
        gestureButtonsRow.addArrangedSubview(permBtn)
        root.addArrangedSubview(gestureButtonsRow)

        let tipLabel = NSTextField(wrappingLabelWithString: "Tip: macOS does not allow apps to block its built-in Show Desktop gesture. Disable Show Desktop in Trackpad Settings → More Gestures, or set Close Gesture above to 'Pinch 4 fingers again'.")
        tipLabel.font = .systemFont(ofSize: 11)
        tipLabel.textColor = .secondaryLabelColor
        tipLabel.preferredMaxLayoutWidth = 490
        root.addArrangedSubview(tipLabel)

        root.addArrangedSubview(makeSeparator())

        // App Discovery section
        let genHeader = NSTextField(labelWithString: "App Discovery & Startup")
        genHeader.font = .systemFont(ofSize: 13, weight: .semibold)
        root.addArrangedSubview(genHeader)

        containersCheckbox.state = settings.scanHomeContainers ? .on : .off
        containersCheckbox.target = self
        containersCheckbox.action = #selector(toggleChanged)
        root.addArrangedSubview(containersCheckbox)

        launchAtLoginCheckbox.state = settings.launchAtLogin ? .on : .off
        launchAtLoginCheckbox.target = self
        launchAtLoginCheckbox.action = #selector(toggleChanged)
        root.addArrangedSubview(launchAtLoginCheckbox)

        let customHeaderRow = NSStackView()
        customHeaderRow.orientation = .horizontal
        customHeaderRow.spacing = 10
        let customLabel = NSTextField(labelWithString: "Additional App Folders:")
        customLabel.font = .systemFont(ofSize: 12, weight: .medium)
        let addFolderBtn = NSButton(title: "Add Folder…", target: self, action: #selector(addFolderTapped))
        customHeaderRow.addArrangedSubview(customLabel)
        customHeaderRow.addArrangedSubview(addFolderBtn)
        root.addArrangedSubview(customHeaderRow)

        customFoldersStack.orientation = .vertical
        customFoldersStack.alignment = .leading
        customFoldersStack.spacing = 4
        rebuildCustomFoldersList()
        root.addArrangedSubview(customFoldersStack)

        if !hiddenApps.isEmpty {
            root.addArrangedSubview(makeSeparator())
            let hiddenHeaderRow = NSStackView()
            hiddenHeaderRow.orientation = .horizontal
            hiddenHeaderRow.spacing = 12
            let hiddenHeader = NSTextField(labelWithString: "Hidden Apps")
            hiddenHeader.font = .systemFont(ofSize: 13, weight: .semibold)
            hiddenHeaderRow.addArrangedSubview(hiddenHeader)
            if hiddenApps.count > 1 {
                let unhideAllBtn = NSButton(title: "Unhide All", target: self, action: #selector(unhideAllTapped(_:)))
                hiddenHeaderRow.addArrangedSubview(unhideAllBtn)
            }
            root.addArrangedSubview(hiddenHeaderRow)

            hiddenStack.orientation = .vertical
            hiddenStack.spacing = 6
            hiddenRestoreButtons.removeAll()
            for app in hiddenApps {
                let row = NSStackView()
                row.orientation = .horizontal
                row.spacing = 10
                let label = NSTextField(labelWithString: app.name)
                let btn = NSButton(title: "Unhide", target: self, action: #selector(unhideTapped(_:)))
                btn.identifier = NSUserInterfaceItemIdentifier(app.id)
                hiddenRestoreButtons.append(btn)
                row.addArrangedSubview(label)
                row.addArrangedSubview(btn)
                hiddenStack.addArrangedSubview(row)
            }
            root.addArrangedSubview(hiddenStack)
        }
    }

    private func makeSeparator() -> NSBox {
        let sep = NSBox()
        sep.boxType = .separator
        sep.translatesAutoresizingMaskIntoConstraints = false
        sep.widthAnchor.constraint(equalToConstant: 490).isActive = true
        return sep
    }

    private func updateGridLabels() {
        columnsValueLabel.stringValue = "Columns: \(columnsStepper.integerValue)"
        rowsValueLabel.stringValue = "Rows: \(rowsStepper.integerValue)"
    }

    private func updateIconSizeLabel() {
        let pct = Int(round(iconSizeSlider.doubleValue * 100))
        iconSizeLabel.stringValue = "Icon Size: \(pct)%"
    }

    private func rebuildCustomFoldersList() {
        customFoldersStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if settings.customFolders.isEmpty {
            let emptyLabel = NSTextField(labelWithString: "None (scans /Applications, /System/Applications, ~/Applications)")
            emptyLabel.font = .systemFont(ofSize: 11)
            emptyLabel.textColor = .secondaryLabelColor
            customFoldersStack.addArrangedSubview(emptyLabel)
            return
        }
        for folder in settings.customFolders {
            let row = NSStackView()
            row.orientation = .horizontal
            row.spacing = 8
            let pathLabel = NSTextField(labelWithString: folder)
            pathLabel.font = .systemFont(ofSize: 11)
            pathLabel.lineBreakMode = .byTruncatingMiddle
            let removeBtn = NSButton(title: "Remove", target: self, action: #selector(removeFolderTapped(_:)))
            removeBtn.identifier = NSUserInterfaceItemIdentifier(folder)
            row.addArrangedSubview(pathLabel)
            row.addArrangedSubview(removeBtn)
            customFoldersStack.addArrangedSubview(row)
        }
    }

    @objc private func gridChanged() {
        updateGridLabels()
        settings.columns = columnsStepper.integerValue
        settings.rows = rowsStepper.integerValue
        onSettingsChanged?(settings)
    }

    @objc private func iconSizeChanged() {
        updateIconSizeLabel()
        settings.iconScale = iconSizeSlider.doubleValue
        onSettingsChanged?(settings)
    }

    @objc private func sortNowTapped() {
        let idx = sortPopup.indexOfSelectedItem
        let options = LayoutStore.SortOption.allCases
        guard idx >= 0 && idx < options.count else { return }
        onSortLayout?(options[idx])
    }

    @objc private func autoOrganizeTapped() {
        guard let win = window else {
            onAutoOrganize?()
            return
        }
        let alert = NSAlert()
        alert.messageText = "Auto-organize apps into folders?"
        alert.informativeText = "Your current folders and icon positions will be replaced with category-based folders."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Auto-Organize")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: win) { [weak self] response in
            if response == .alertFirstButtonReturn {
                self?.onAutoOrganize?()
            }
        }
    }

    @objc private func toggleChanged() {
        settings.hideMenuBarAndDock = (hideMenuBarAndDockCheckbox.state == .on)
        settings.enableTrackpadPinch = (pinchCheckbox.state == .on)
        let closeIdx = closeGesturePopup.indexOfSelectedItem
        let modes = AppSettings.CloseGestureMode.allCases
        if closeIdx >= 0 && closeIdx < modes.count {
            settings.closeGestureMode = modes[closeIdx]
        }
        let arrowIdx = searchArrowPopup.indexOfSelectedItem
        let arrowModes = AppSettings.SearchArrowKeyMode.allCases
        if arrowIdx >= 0 && arrowIdx < arrowModes.count {
            settings.searchArrowKeyMode = arrowModes[arrowIdx]
        }
        let scrollIdx = verticalScrollPopup.indexOfSelectedItem
        let scrollModes = AppSettings.VerticalScrollPageMode.allCases
        if scrollIdx >= 0 && scrollIdx < scrollModes.count {
            settings.verticalScrollPageMode = scrollModes[scrollIdx]
        }
        settings.scanHomeContainers = (containersCheckbox.state == .on)
        settings.launchAtLogin = (launchAtLoginCheckbox.state == .on)
        onSettingsChanged?(settings)
    }

    @objc private func sliderChanged() {
        let inverted = Float(0.48 - sensitivitySlider.doubleValue)
        settings.pinchSensitivity = max(0.12, min(0.36, inverted))
        onSettingsChanged?(settings)
    }

    @objc private func openTrackpadSettings() {
        SystemGestureManager.openTrackpadSettings()
    }

    @objc private func openPrivacySettings() {
        SystemGestureManager.openPrivacySettings()
    }

    @objc private func addFolderTapped() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Add App Folder"
        if panel.runModal() == .OK, let url = panel.url {
            let path = url.path
            if !settings.customFolders.contains(path) {
                settings.customFolders.append(path)
                rebuildCustomFoldersList()
                onSettingsChanged?(settings)
            }
        }
    }

    @objc private func removeFolderTapped(_ sender: NSButton) {
        guard let path = sender.identifier?.rawValue else { return }
        settings.customFolders.removeAll { $0 == path }
        rebuildCustomFoldersList()
        onSettingsChanged?(settings)
    }

    @objc private func unhideTapped(_ sender: NSButton) {
        guard let appID = sender.identifier?.rawValue else { return }
        onUnhideApp?(appID)
        sender.isEnabled = false
        sender.title = "Restored"
    }

    @objc private func unhideAllTapped(_ sender: NSButton) {
        onUnhideAllApps?(hiddenApps.map(\.id))
        for btn in hiddenRestoreButtons {
            btn.isEnabled = false
            btn.title = "Restored"
        }
        sender.isEnabled = false
        sender.title = "All Restored"
    }

    @objc private func resetTapped() {
        guard let win = window else {
            onResetLayout?()
            return
        }
        let alert = NSAlert()
        alert.messageText = "Reset layout to default?"
        alert.informativeText = "All custom folders and icon positions will be reset to the default layout. Hidden apps will remain hidden."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Reset")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: win) { [weak self] response in
            if response == .alertFirstButtonReturn {
                self?.onResetLayout?()
            }
        }
    }

    private func refreshShortcutUI() {
        if isRecordingShortcut {
            shortcutRecordButton.title = "Press shortcut… (Esc to cancel)"
            shortcutClearButton.isEnabled = false
        } else if let shortcut = settings.globalShortcut {
            shortcutRecordButton.title = shortcut.displayString
            shortcutClearButton.isEnabled = true
        } else {
            shortcutRecordButton.title = "Off — Click to Record…"
            shortcutClearButton.isEnabled = false
        }
    }

    private func stopRecordingShortcut() {
        if let monitor = shortcutKeyMonitor {
            NSEvent.removeMonitor(monitor)
            shortcutKeyMonitor = nil
        }
        if isRecordingShortcut {
            isRecordingShortcut = false
            onShortcutRecordingChanged?(false)
            refreshShortcutUI()
        }
    }

    @objc private func recordShortcutTapped() {
        if isRecordingShortcut {
            stopRecordingShortcut()
            return
        }
        isRecordingShortcut = true
        onShortcutRecordingChanged?(true)
        refreshShortcutUI()
        shortcutKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if event.keyCode == 53 {
                self.stopRecordingShortcut()
                return nil
            }
            if let captured = HotKeyManager.captureShortcut(from: event) {
                self.settings.globalShortcut = captured
                self.stopRecordingShortcut()
                self.onSettingsChanged?(self.settings)
                return nil
            }
            NSSound.beep()
            return nil
        }
    }

    @objc private func clearShortcutTapped() {
        stopRecordingShortcut()
        settings.globalShortcut = nil
        refreshShortcutUI()
        onSettingsChanged?(settings)
    }

    func windowWillClose(_ notification: Notification) {
        stopRecordingShortcut()
        onClosed?()
    }
}
