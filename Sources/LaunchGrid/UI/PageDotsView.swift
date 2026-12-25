import AppKit

final class PageDotsView: NSView {
    var onSelectPage: ((Int) -> Void)?

    private var pageCount: Int = 1
    private var currentPage: Int = 0
    private let stackView = NSStackView()
    private var glassHost: NSView!
    private var dotButtons: [NSButton] = []

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setup() {
        stackView.orientation = .horizontal
        stackView.alignment = .centerY
        stackView.spacing = 8
        stackView.edgeInsets = NSEdgeInsets(top: 6, left: 12, bottom: 6, right: 12)
        stackView.translatesAutoresizingMaskIntoConstraints = false

        let container = NSView()
        container.addSubview(stackView)
        NSLayoutConstraint.activate([
            stackView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            stackView.topAnchor.constraint(equalTo: container.topAnchor),
            stackView.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])

        glassHost = GlassFactory.makeGlassView(
            style: .clear,
            cornerRadius: 11,
            tint: NSColor.white.withAlphaComponent(0.05),
            interactive: true,
            content: container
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
                btn.layer?.cornerRadius = 4
                btn.tag = idx
                btn.target = self
                btn.action = #selector(dotTapped(_:))
                btn.translatesAutoresizingMaskIntoConstraints = false
                NSLayoutConstraint.activate([
                    btn.widthAnchor.constraint(equalToConstant: 8),
                    btn.heightAnchor.constraint(equalToConstant: 8)
                ])
                stackView.addArrangedSubview(btn)
                dotButtons.append(btn)
            }
        }

        for (idx, btn) in dotButtons.enumerated() {
            let active = (idx == self.currentPage)
            btn.layer?.backgroundColor = active
                ? NSColor.white.withAlphaComponent(0.95).cgColor
                : NSColor.white.withAlphaComponent(0.32).cgColor
        }
    }

    @objc private func dotTapped(_ sender: NSButton) {
        onSelectPage?(sender.tag)
    }
}
