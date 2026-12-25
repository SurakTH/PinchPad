import AppKit

final class PageDotsView: NSView {
    var onSelectPage: ((Int) -> Void)?

    private var pageCount: Int = 1
    private var currentPage: Int = 0
    private let stackView = NSStackView()
    private var dotButtons: [NSButton] = []

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setup() {
        wantsLayer = true
        stackView.orientation = .horizontal
        stackView.alignment = .centerY
        stackView.spacing = 10
        stackView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stackView)

        NSLayoutConstraint.activate([
            stackView.leadingAnchor.constraint(equalTo: leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: trailingAnchor),
            stackView.topAnchor.constraint(equalTo: topAnchor),
            stackView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    func update(pageCount: Int, currentPage: Int) {
        self.pageCount = max(1, pageCount)
        self.currentPage = max(0, min(currentPage, self.pageCount - 1))
        isHidden = self.pageCount <= 1

        if dotButtons.count != self.pageCount {
            dotButtons.forEach { $0.removeFromSuperview() }
            dotButtons.removeAll()
            for idx in 0..<self.pageCount {
                let btn = NSButton()
                btn.isBordered = false
                btn.title = ""
                btn.wantsLayer = true
                btn.layer?.cornerRadius = 3.5
                btn.layer?.shadowColor = NSColor.black.withAlphaComponent(0.45).cgColor
                btn.layer?.shadowOffset = CGSize(width: 0, height: -0.5)
                btn.layer?.shadowRadius = 1.5
                btn.layer?.shadowOpacity = 1.0
                btn.tag = idx
                btn.target = self
                btn.action = #selector(dotTapped(_:))
                btn.translatesAutoresizingMaskIntoConstraints = false
                NSLayoutConstraint.activate([
                    btn.widthAnchor.constraint(equalToConstant: 7),
                    btn.heightAnchor.constraint(equalToConstant: 7)
                ])
                stackView.addArrangedSubview(btn)
                dotButtons.append(btn)
            }
        }

        for (idx, btn) in dotButtons.enumerated() {
            let active = (idx == self.currentPage)
            btn.layer?.backgroundColor = active
                ? NSColor.white.withAlphaComponent(0.95).cgColor
                : NSColor.white.withAlphaComponent(0.35).cgColor
        }
    }

    @objc private func dotTapped(_ sender: NSButton) {
        onSelectPage?(sender.tag)
    }
}
