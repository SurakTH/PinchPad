import AppKit
import UniformTypeIdentifiers

final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    var onSettingsChanged: ((AppSettings) -> Void)?
    var onSortLayout: ((LayoutStore.SortOption) -> Void)?
    var onAutoOrganize: (() -> Void)?
    var onResetLayout: (() -> Void)?
    var onUnhideApp: ((String) -> Void)?
    var onClosed: (() -> Void)?

    private var settings: AppSettings
    private let hiddenApps: [AppItem]

    private let columnsValueLabel = NSTextField(labelWithString: "")
    private let rowsValueLabel = NSTextField(labelWithString: "")
    private let columnsStepper = NSStepper()
    private let rowsStepper = NSStepper()
    private let iconSizeLabel = NSTextField(labelWithString: "")
    private let iconSizeSlider = NSSlider(value: 1.0, minValue: 0.85, maxValue: 1.20, target: nil, action: nil)
    private let dockIconPreview = NSImageView()
    private let resetDockIconButton = NSButton(title: "Reset to Default", target: nil, action: nil)
    private let sortPopup = NSPopUpButton()
    private let pinchCheckbox = NSButton(checkboxWithTitle: "Enable 4-finger trackpad pinch gesture", target: nil, action: nil)
    private let closeGesturePopup = NSPopUpButton()
    private let sensitivitySlider = NSSlider(value: 0.22, minValue: 0.12, maxValue: 0.36, target: nil, action: nil)
    private let containersCheckbox = NSButton(checkboxWithTitle: "Scan Home container app folders (~/Library/Containers/*/Applications)", target: nil, action: nil)
    private let launchAtLoginCheckbox = NSButton(checkboxWithTitle: "Launch at Login", target: nil, action: nil)
    private let customFoldersStack = NSStackView()
    private let hiddenStack = NSStackView()

    init(settings: AppSettings, hiddenApps: [AppItem]) {
        self.settings = settings
        self.hiddenApps = hiddenApps

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 540, height: 680),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "PinchPad Settings"
        window.center()
        window.isReleasedWhenClosed = false

        super.init(window: window)
        window.delegate = self
        setupUI()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupUI() {
        guard let contentView = window?.contentView else { return }

        let root = NSStackView()
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 13
        root.edgeInsets = NSEdgeInsets(top: 20, left: 24, bottom: 20, right: 24)
        root.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(root)

        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            root.topAnchor.constraint(equalTo: contentView.topAnchor),
            root.bottomAnchor.constraint(equalTo: contentView.bottomAnchor)
        ])

        // Grid section
        let gridHeader = NSTextField(labelWithString: "Grid Layout & Icon Size")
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

        let dockIconRow = NSStackView()
        dockIconRow.orientation = .horizontal
        dockIconRow.alignment = .centerY
        dockIconRow.spacing = 10
        let dockIconLabel = NSTextField(labelWithString: "Dock Icon:")
        dockIconLabel.font = .systemFont(ofSize: 12)
        dockIconPreview.imageScaling = .scaleProportionallyUpOrDown
        dockIconPreview.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            dockIconPreview.widthAnchor.constraint(equalToConstant: 28),
            dockIconPreview.heightAnchor.constraint(equalToConstant: 28)
        ])
        let chooseDockIconBtn = NSButton(title: "Choose Custom Icon…", target: self, action: #selector(chooseDockIconTapped))
        resetDockIconButton.target = self
        resetDockIconButton.action = #selector(resetDockIconTapped)
        refreshDockIconPreview()
        dockIconRow.addArrangedSubview(dockIconLabel)
        dockIconRow.addArrangedSubview(dockIconPreview)
        dockIconRow.addArrangedSubview(chooseDockIconBtn)
        dockIconRow.addArrangedSubview(resetDockIconButton)
        root.addArrangedSubview(dockIconRow)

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

        // Gesture section
        let gestureHeader = NSTextField(labelWithString: "Trackpad Gesture")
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
            let hiddenHeader = NSTextField(labelWithString: "Hidden Apps")
            hiddenHeader.font = .systemFont(ofSize: 13, weight: .semibold)
            root.addArrangedSubview(hiddenHeader)

            hiddenStack.orientation = .vertical
            hiddenStack.spacing = 6
            for app in hiddenApps.prefix(4) {
                let row = NSStackView()
                row.orientation = .horizontal
                row.spacing = 10
                let label = NSTextField(labelWithString: app.name)
                let btn = NSButton(title: "Unhide", target: self, action: #selector(unhideTapped(_:)))
                btn.identifier = NSUserInterfaceItemIdentifier(app.id)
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

    private func refreshDockIconPreview() {
        dockIconPreview.image = NSApp.applicationIconImage
        resetDockIconButton.isEnabled = CustomIconManager.hasCustomIcon
    }

    @objc private func chooseDockIconTapped() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [
            .png,
            .icns,
            .jpeg,
            .heic,
            .tiff,
            UTType(filenameExtension: "webp")
        ].compactMap { $0 }
        panel.prompt = "Use Icon"
        if panel.runModal() == .OK, let url = panel.url {
            if CustomIconManager.installCustomIcon(from: url) {
                refreshDockIconPreview()
            }
        }
    }

    @objc private func resetDockIconTapped() {
        CustomIconManager.resetToDefaultIcon()
        refreshDockIconPreview()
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
        onAutoOrganize?()
    }

    @objc private func toggleChanged() {
        settings.enableTrackpadPinch = (pinchCheckbox.state == .on)
        let closeIdx = closeGesturePopup.indexOfSelectedItem
        let modes = AppSettings.CloseGestureMode.allCases
        if closeIdx >= 0 && closeIdx < modes.count {
            settings.closeGestureMode = modes[closeIdx]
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

    @objc private func resetTapped() {
        onResetLayout?()
    }

    func windowWillClose(_ notification: Notification) {
        onClosed?()
    }
}
