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
            if newValue.isEmpty {
                deactivateInputIfEmpty()
            } else {
                activateInput(focus: false)
            }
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

        let centerIcon = NSImageView()
        if let sym = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "Search") {
            let cfg = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
            centerIcon.image = sym.withSymbolConfiguration(cfg)
        }
        centerIcon.contentTintColor = NSColor.white.withAlphaComponent(0.76)

        let centerLabel = NSTextField(labelWithString: "Search")
        centerLabel.font = NSFont.systemFont(ofSize: 13.5, weight: .regular)
        centerLabel.textColor = NSColor.white.withAlphaComponent(0.76)

        centeredPlaceholderStack.orientation = .horizontal
        centeredPlaceholderStack.alignment = .centerY
        centeredPlaceholderStack.spacing = 6
        centeredPlaceholderStack.addArrangedSubview(centerIcon)
        centeredPlaceholderStack.addArrangedSubview(centerLabel)
        centeredPlaceholderStack.translatesAutoresizingMaskIntoConstraints = false

        if let symbol = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "Search") {
            let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
            leftIconView.image = symbol.withSymbolConfiguration(config)
        }
        leftIconView.contentTintColor = NSColor.white.withAlphaComponent(0.78)
        leftIconView.isHidden = true
        leftIconView.translatesAutoresizingMaskIntoConstraints = false

        textField.isBordered = false
        textField.drawsBackground = false
        textField.focusRingType = .none
        textField.font = NSFont.systemFont(ofSize: 13.5, weight: .regular)
        textField.textColor = .white
        textField.isHidden = true
        textField.delegate = self
        textField.translatesAutoresizingMaskIntoConstraints = false

        if let clearSymbol = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "Clear") {
            let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .medium)
            clearButton.image = clearSymbol.withSymbolConfiguration(config)
        }
        clearButton.isBordered = false
        clearButton.contentTintColor = NSColor.white.withAlphaComponent(0.62)
        clearButton.target = self
        clearButton.action = #selector(clearTapped)
        clearButton.isHidden = true
        clearButton.translatesAutoresizingMaskIntoConstraints = false

        innerContent.wantsLayer = true
        innerContent.addSubview(centeredPlaceholderStack)
        innerContent.addSubview(leftIconView)
        innerContent.addSubview(textField)
        innerContent.addSubview(clearButton)

        NSLayoutConstraint.activate([
            centeredPlaceholderStack.centerXAnchor.constraint(equalTo: innerContent.centerXAnchor),
            centeredPlaceholderStack.centerYAnchor.constraint(equalTo: innerContent.centerYAnchor),

            leftIconView.leadingAnchor.constraint(equalTo: innerContent.leadingAnchor, constant: 14),
            leftIconView.centerYAnchor.constraint(equalTo: innerContent.centerYAnchor),
            leftIconView.widthAnchor.constraint(equalToConstant: 14),
            leftIconView.heightAnchor.constraint(equalToConstant: 14),

            clearButton.trailingAnchor.constraint(equalTo: innerContent.trailingAnchor, constant: -10),
            clearButton.centerYAnchor.constraint(equalTo: innerContent.centerYAnchor),
            clearButton.widthAnchor.constraint(equalToConstant: 16),
            clearButton.heightAnchor.constraint(equalToConstant: 16),

            textField.leadingAnchor.constraint(equalTo: leftIconView.trailingAnchor, constant: 7),
            textField.trailingAnchor.constraint(equalTo: clearButton.leadingAnchor, constant: -4),
            textField.centerYAnchor.constraint(equalTo: innerContent.centerYAnchor)
        ])

        glassHost = GlassFactory.makeGlassView(
            style: .regular,
            cornerRadius: 17,
            tint: NSColor.black.withAlphaComponent(0.16),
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

    override func mouseDown(with event: NSEvent) {
        activateInput(focus: true)
    }

    func activateInput(focus: Bool) {
        centeredPlaceholderStack.isHidden = true
        leftIconView.isHidden = false
        textField.isHidden = false
        clearButton.isHidden = textField.stringValue.isEmpty
        if focus {
            window?.makeFirstResponder(textField)
        }
    }

    func deactivateInputIfEmpty() {
        guard textField.stringValue.isEmpty else { return }
        centeredPlaceholderStack.isHidden = false
        leftIconView.isHidden = true
        textField.isHidden = true
        clearButton.isHidden = true
        if window?.firstResponder === textField.currentEditor() {
            window?.makeFirstResponder(nil)
        }
    }

    func focusAndAppend(_ text: String) {
        activateInput(focus: true)
        let updated = textField.stringValue + text
        textField.stringValue = updated
        if let editor = textField.currentEditor() {
            editor.selectedRange = NSRange(location: (updated as NSString).length, length: 0)
        }
        clearButton.isHidden = updated.isEmpty
        onQueryChanged?(updated)
    }

    func clear() {
        textField.stringValue = ""
        deactivateInputIfEmpty()
        onQueryChanged?("")
    }

    @objc private func clearTapped() {
        clear()
    }

    func controlTextDidChange(_ obj: Notification) {
        let isEmpty = textField.stringValue.isEmpty
        clearButton.isHidden = isEmpty
        onQueryChanged?(textField.stringValue)
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        deactivateInputIfEmpty()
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
