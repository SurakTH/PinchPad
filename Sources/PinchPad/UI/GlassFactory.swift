import AppKit

enum GlassStyle {
    case regular
    case clear
}

enum GlassFactory {
    static func makeGlassView(
        style: GlassStyle = .regular,
        cornerRadius: CGFloat,
        tint: NSColor? = nil,
        interactive: Bool = false,
        content: NSView? = nil
    ) -> NSView {
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.cornerRadius = cornerRadius
            glass.style = (style == .clear) ? .clear : .regular
            glass.tintColor = tint
            if #available(macOS 27.0, *) {
                glass.effectIsInteractive = interactive
            }
            if let content {
                content.translatesAutoresizingMaskIntoConstraints = true
                content.autoresizingMask = [.width, .height]
                glass.contentView = content
            }
            return glass
        } else {
            let effect = NSVisualEffectView()
            effect.material = .hudWindow
            effect.blendingMode = .withinWindow
            effect.state = .active
            effect.wantsLayer = true
            effect.layer?.cornerRadius = cornerRadius
            effect.layer?.masksToBounds = true
            effect.layer?.borderWidth = 0.5
            effect.layer?.borderColor = NSColor.white.withAlphaComponent(0.24).cgColor
            if let tint {
                effect.layer?.backgroundColor = tint.cgColor
            }
            if let content {
                content.translatesAutoresizingMaskIntoConstraints = false
                effect.addSubview(content)
                NSLayoutConstraint.activate([
                    content.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
                    content.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
                    content.topAnchor.constraint(equalTo: effect.topAnchor),
                    content.bottomAnchor.constraint(equalTo: effect.bottomAnchor)
                ])
            }
            return effect
        }
    }

    static func makeGlassContainer(spacing: CGFloat = 16, content: NSView) -> NSView {
        if #available(macOS 26.0, *) {
            let container = NSGlassEffectContainerView()
            container.spacing = spacing
            content.translatesAutoresizingMaskIntoConstraints = true
            content.autoresizingMask = [.width, .height]
            container.contentView = content
            return container
        } else {
            return content
        }
    }
}
