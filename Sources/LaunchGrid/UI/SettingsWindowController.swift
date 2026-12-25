import AppKit

final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    var onSettingsChanged: ((AppSettings) -> Void)?
    var onResetLayout: (() -> Void)?
    var onUnhideApp: ((String) -> Void)?
    var onClosed: (() -> Void)?

    private var settings: AppSettings
    private let hiddenApps: [AppItem]

    private let columnsValueLabel = NSTextField(labelWithString: "")
    private let rowsValueLabel = NSTextField(labelWithString: "")
    private let columnsStepper = NSStepper()
    private let rowsStepper = NSStepper()
    private let pinchCheckbox = NSButton(checkboxWithTitle: "Enable 4-finger trackpad pinch gesture", target: nil, action: nil)
    private let sensitivitySlider = NSSlider(value: 0.22, minValue: 0.12, maxValue: 0.36, target: nil, action: nil)
    private let playCoverCheckbox = NSButton(checkboxWithTitle: "Include PlayCover iOS apps", target: nil, action: nil)
    private let launchAtLoginCheckbox = NSButton(checkboxWithTitle: "Launch at Login", target: nil, action: nil)
    private let hiddenStack = NSStackView()

    init(settings: AppSettings, hiddenApps: [AppItem]) {
        self.settings = settings
        self.hiddenApps = hiddenApps

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 430),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "LaunchGrid Settings"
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
        root.spacing = 16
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
        let gridHeader = NSTextField(labelWithString: "Grid Layout")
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

        root.addArrangedSubview(makeSeparator())

        // Gesture section
        let gestureHeader = NSTextField(labelWithString: "Trackpad Gesture")
        gestureHeader.font = .systemFont(ofSize: 13, weight: .semibold)
        root.addArrangedSubview(gestureHeader)

        pinchCheckbox.state = settings.enableTrackpadPinch ? .on : .off
        pinchCheckbox.target = self
        pinchCheckbox.action = #selector(toggleChanged)
        root.addArrangedSubview(pinchCheckbox)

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

        let permBtn = NSButton(title: "Open Privacy & Security Settings…", target: self, action: #selector(openPrivacySettings))
        root.addArrangedSubview(permBtn)

        root.addArrangedSubview(makeSeparator())

        // General section
        let genHeader = NSTextField(labelWithString: "General & Sources")
        genHeader.font = .systemFont(ofSize: 13, weight: .semibold)
        root.addArrangedSubview(genHeader)

        playCoverCheckbox.state = settings.includePlayCover ? .on : .off
        playCoverCheckbox.target = self
        playCoverCheckbox.action = #selector(toggleChanged)
        root.addArrangedSubview(playCoverCheckbox)

        launchAtLoginCheckbox.state = settings.launchAtLogin ? .on : .off
        launchAtLoginCheckbox.target = self
        launchAtLoginCheckbox.action = #selector(toggleChanged)
        root.addArrangedSubview(launchAtLoginCheckbox)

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

        let footer = NSStackView()
        footer.orientation = .horizontal
        let resetBtn = NSButton(title: "Reset Layout to Default", target: self, action: #selector(resetTapped))
        footer.addArrangedSubview(resetBtn)
        root.addArrangedSubview(footer)
    }

    private func makeSeparator() -> NSBox {
        let sep = NSBox()
        sep.boxType = .separator
        sep.translatesAutoresizingMaskIntoConstraints = false
        sep.widthAnchor.constraint(equalToConstant: 410).isActive = true
        return sep
    }

    private func updateGridLabels() {
        columnsValueLabel.stringValue = "Columns: \(columnsStepper.integerValue)"
        rowsValueLabel.stringValue = "Rows: \(rowsStepper.integerValue)"
    }

    @objc private func gridChanged() {
        updateGridLabels()
        settings.columns = columnsStepper.integerValue
        settings.rows = rowsStepper.integerValue
        onSettingsChanged?(settings)
    }

    @objc private func toggleChanged() {
        settings.enableTrackpadPinch = (pinchCheckbox.state == .on)
        settings.includePlayCover = (playCoverCheckbox.state == .on)
        settings.launchAtLogin = (launchAtLoginCheckbox.state == .on)
        onSettingsChanged?(settings)
    }

    @objc private func sliderChanged() {
        let inverted = Float(0.48 - sensitivitySlider.doubleValue)
        settings.pinchSensitivity = max(0.12, min(0.36, inverted))
        onSettingsChanged?(settings)
    }

    @objc private func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
            NSWorkspace.shared.open(url)
        }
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
