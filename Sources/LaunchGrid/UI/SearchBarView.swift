import AppKit

final class SearchBarView: NSView, NSTextFieldDelegate {
    var onQueryChanged: ((String) -> Void)?
    var onSubmit: (() -> Void)?
    var onEscape: (() -> Void)?

    private let innerContent = NSView()
    private let centeredPlaceholderStack = NSStackView()
    private let leftIconView = NSImageView()
    private let textField = NSTextField()
    private let clearButton = NSButton()
    private var glassHost: NSView!

    var query: String {
        get { textField.stringValue }
        set {
            textField.stringValue = newValue
            updateSearchAppearance()
            onQueryChanged?(newValue)
        }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setup() {
        wantsLayer = true
        appearance = NSAppearance(named: .darkAqua)

        // Centered placeholder ("🔍 Search") matching classic Apple Launchpad
        let centerIcon = NSImageView()
        if let sym = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "Search") {
            let cfg = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
            centerIcon.image = sym.withSymbolConfiguration(cfg)
        }
        centerIcon.contentTintColor = NSColor.white.withAlphaComponent(0.72)

        let centerLabel = NSTextField(labelWithString: "Search")
        centerLabel.font = NSFont.systemFont(ofSize: 13.5, weight: .regular)
        centerLabel.textColor = NSColor.white.withAlphaComponent(0.72)

        centeredPlaceholderStack.orientation = .horizontal
        centeredPlaceholderStack.alignment = .centerY
        centeredPlaceholderStack.spacing = 6
        centeredPlaceholderStack.addArrangedSubview(centerIcon)
        centeredPlaceholderStack.addArrangedSubview(centerLabel)
        centeredPlaceholderStack.translatesAutoresizingMaskIntoConstraints = false

        // Left-aligned icon shown while typing
        if let symbol = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "Search") {
            let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
            leftIconView.image = symbol.withSymbolConfiguration(config)
        }
        leftIconView.contentTintColor = NSColor.white.withAlphaComponent(0.75)
        leftIconView.isHidden = true
        leftIconView.translatesAutoresizingMaskIntoConstraints = false

        textField.isBordered = false
        textField.drawsBackground = false
        textField.focusRingType = .none
        textField.font = NSFont.systemFont(ofSize: 13.5, weight: .regular)
        textField.textColor = .white
        textField.delegate = self
        textField.translatesAutoresizingMaskIntoConstraints = false

        if let clearSymbol = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "Clear") {
            let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
            clearButton.image = clearSymbol.withSymbolConfiguration(config)
        }
        clearButton.isBordered = false
        clearButton.contentTintColor = NSColor.white.withAlphaComponent(0.60)
        clearButton.target = self
        clearButton.action = #selector(clearTapped)
        clearButton.isHidden = true
        clearButton.translatesAutoresizingMaskIntoConstraints = false

        innerContent.wantsLayer = true
        innerContent.layer?.borderWidth = 0.5
        innerContent.layer?.borderColor = NSColor.white.withAlphaComponent(0.26).cgColor
        innerContent.layer?.cornerRadius = 7
        innerContent.addSubview(centeredPlaceholderStack)
        innerContent.addSubview(leftIconView)
        innerContent.addSubview(textField)
        innerContent.addSubview(clearButton)

        NSLayoutConstraint.activate([
            centeredPlaceholderStack.centerXAnchor.constraint(equalTo: innerContent.centerXAnchor),
            centeredPlaceholderStack.centerYAnchor.constraint(equalTo: innerContent.centerYAnchor),

            leftIconView.leadingAnchor.constraint(equalTo: innerContent.leadingAnchor, constant: 10),
            leftIconView.centerYAnchor.constraint(equalTo: innerContent.centerYAnchor),
            leftIconView.widthAnchor.constraint(equalToConstant: 14),
            leftIconView.heightAnchor.constraint(equalToConstant: 14),

            clearButton.trailingAnchor.constraint(equalTo: innerContent.trailingAnchor, constant: -8),
            clearButton.centerYAnchor.constraint(equalTo: innerContent.centerYAnchor),
            clearButton.widthAnchor.constraint(equalToConstant: 16),
            clearButton.heightAnchor.constraint(equalToConstant: 16),

            textField.leadingAnchor.constraint(equalTo: leftIconView.trailingAnchor, constant: 6),
            textField.trailingAnchor.constraint(equalTo: clearButton.leadingAnchor, constant: -4),
            textField.centerYAnchor.constraint(equalTo: innerContent.centerYAnchor)
        ])

        glassHost = GlassFactory.makeGlassView(
            style: .clear,
            cornerRadius: 7,
            tint: NSColor.black.withAlphaComponent(0.18),
            interactive: true,
            content: innerContent
        )
        glassHost.appearance = NSAppearance(named: .darkAqua)
        glassHost.translatesAutoresizingMaskIntoConstraints = false
        addSubview(glassHost)

        NSLayoutConstraint.activate([
            glassHost.leadingAnchor.constraint(equalTo: leadingAnchor),
            glassHost.trailingAnchor.constraint(equalTo: trailingAnchor),
            glassHost.topAnchor.constraint(equalTo: topAnchor),
            glassHost.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    func focusAndAppend(_ text: String) {
        if window?.firstResponder != textField.currentEditor() {
            window?.makeFirstResponder(textField)
        }
        let updated = textField.stringValue + text
        textField.stringValue = updated
        if let editor = textField.currentEditor() {
            editor.selectedRange = NSRange(location: (updated as NSString).length, length: 0)
        }
        updateSearchAppearance()
        onQueryChanged?(updated)
    }

    func focus() {
        window?.makeFirstResponder(textField)
    }

    func clear() {
        query = ""
    }

    @objc private func clearTapped() {
        clear()
    }

    private func updateSearchAppearance() {
        let isEmpty = textField.stringValue.isEmpty
        centeredPlaceholderStack.isHidden = !isEmpty
        leftIconView.isHidden = isEmpty
        clearButton.isHidden = isEmpty
    }

    func controlTextDidChange(_ obj: Notification) {
        updateSearchAppearance()
        onQueryChanged?(textField.stringValue)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            onSubmit?()
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            onEscape?()
            return true
        }
        return false
    }
}
