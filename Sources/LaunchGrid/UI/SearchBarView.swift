import AppKit

final class SearchBarView: NSView, NSTextFieldDelegate {
    var onQueryChanged: ((String) -> Void)?
    var onSubmit: (() -> Void)?
    var onEscape: (() -> Void)?

    private let innerContent = NSView()
    private let iconView = NSImageView()
    private let textField = NSTextField()
    private let clearButton = NSButton()
    private var glassHost: NSView!

    var query: String {
        get { textField.stringValue }
        set {
            textField.stringValue = newValue
            updateClearButtonVisibility()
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

        if let symbol = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "Search") {
            let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
            iconView.image = symbol.withSymbolConfiguration(config)
        }
        iconView.contentTintColor = NSColor.white.withAlphaComponent(0.75)
        iconView.translatesAutoresizingMaskIntoConstraints = false

        textField.isBordered = false
        textField.drawsBackground = false
        textField.focusRingType = .none
        textField.font = NSFont.systemFont(ofSize: 15, weight: .regular)
        textField.textColor = .white
        textField.placeholderAttributedString = NSAttributedString(
            string: "Search",
            attributes: [
                .foregroundColor: NSColor.white.withAlphaComponent(0.55),
                .font: NSFont.systemFont(ofSize: 15, weight: .regular)
            ]
        )
        textField.delegate = self
        textField.translatesAutoresizingMaskIntoConstraints = false

        if let clearSymbol = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "Clear") {
            let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
            clearButton.image = clearSymbol.withSymbolConfiguration(config)
        }
        clearButton.isBordered = false
        clearButton.contentTintColor = NSColor.white.withAlphaComponent(0.65)
        clearButton.target = self
        clearButton.action = #selector(clearTapped)
        clearButton.isHidden = true
        clearButton.translatesAutoresizingMaskIntoConstraints = false

        innerContent.addSubview(iconView)
        innerContent.addSubview(textField)
        innerContent.addSubview(clearButton)

        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: innerContent.leadingAnchor, constant: 14),
            iconView.centerYAnchor.constraint(equalTo: innerContent.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 16),
            iconView.heightAnchor.constraint(equalToConstant: 16),

            clearButton.trailingAnchor.constraint(equalTo: innerContent.trailingAnchor, constant: -10),
            clearButton.centerYAnchor.constraint(equalTo: innerContent.centerYAnchor),
            clearButton.widthAnchor.constraint(equalToConstant: 18),
            clearButton.heightAnchor.constraint(equalToConstant: 18),

            textField.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 8),
            textField.trailingAnchor.constraint(equalTo: clearButton.leadingAnchor, constant: -6),
            textField.centerYAnchor.constraint(equalTo: innerContent.centerYAnchor)
        ])

        glassHost = GlassFactory.makeGlassView(
            style: .regular,
            cornerRadius: 19,
            tint: NSColor.white.withAlphaComponent(0.06),
            interactive: true,
            content: innerContent
        )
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
        updateClearButtonVisibility()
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

    private func updateClearButtonVisibility() {
        clearButton.isHidden = textField.stringValue.isEmpty
    }

    func controlTextDidChange(_ obj: Notification) {
        updateClearButtonVisibility()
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
