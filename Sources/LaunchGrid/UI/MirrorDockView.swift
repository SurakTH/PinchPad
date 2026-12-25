import AppKit
import QuartzCore

final class MirrorDockView: NSView {
    var onLaunchApp: ((URL) -> Void)?
    var onDismissRequested: (() -> Void)?

    private struct DockEntry {
        let name: String
        let url: URL
        let bundleID: String?
        let isRunning: Bool
        let isSeparatorBefore: Bool
    }

    private let stackView = NSStackView()
    private var glassHost: NSView!

    init(maxWidth: CGFloat) {
        super.init(frame: .zero)
        setup(maxWidth: maxWidth)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setup(maxWidth: CGFloat) {
        wantsLayer = true
        appearance = NSAppearance(named: .darkAqua)

        let entries = loadDockEntries()
        let itemCount = max(1, entries.count)
        let separatorCount = entries.filter(\.isSeparatorBefore).count
        let spacing: CGFloat = 6
        let horizontalPad: CGFloat = 12
        let usable = maxWidth - horizontalPad * 2 - CGFloat(separatorCount) * 14 - CGFloat(itemCount - 1) * spacing
        let iconSize = max(30, min(48, floor(usable / CGFloat(itemCount))))

        stackView.orientation = .horizontal
        stackView.alignment = .centerY
        stackView.spacing = spacing
        stackView.edgeInsets = NSEdgeInsets(top: 6, left: horizontalPad, bottom: 4, right: horizontalPad)
        stackView.translatesAutoresizingMaskIntoConstraints = false

        for entry in entries {
            if entry.isSeparatorBefore {
                let sep = NSView()
                sep.wantsLayer = true
                sep.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.26).cgColor
                sep.translatesAutoresizingMaskIntoConstraints = false
                NSLayoutConstraint.activate([
                    sep.widthAnchor.constraint(equalToConstant: 1),
                    sep.heightAnchor.constraint(equalToConstant: iconSize * 0.78)
                ])
                stackView.addArrangedSubview(sep)
            }

            let itemView = MirrorDockItemView(
                name: entry.name,
                url: entry.url,
                bundleID: entry.bundleID,
                isRunning: entry.isRunning,
                iconSize: iconSize
            )
            itemView.onClick = { [weak self] url, bundleID in
                if bundleID == Bundle.main.bundleIdentifier || url.lastPathComponent == "LaunchGrid.app" {
                    self?.onDismissRequested?()
                } else {
                    self?.onLaunchApp?(url)
                }
            }
            stackView.addArrangedSubview(itemView)
        }

        let contentWrapper = NSView()
        contentWrapper.addSubview(stackView)
        NSLayoutConstraint.activate([
            stackView.leadingAnchor.constraint(equalTo: contentWrapper.leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: contentWrapper.trailingAnchor),
            stackView.topAnchor.constraint(equalTo: contentWrapper.topAnchor),
            stackView.bottomAnchor.constraint(equalTo: contentWrapper.bottomAnchor)
        ])

        glassHost = GlassFactory.makeGlassView(
            style: .regular,
            cornerRadius: 20,
            tint: NSColor.black.withAlphaComponent(0.22),
            interactive: true,
            content: contentWrapper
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

    private func loadDockEntries() -> [DockEntry] {
        let runningApps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        var runningBundleIDs = Set<String>()
        var runningPaths = Set<String>()
        for app in runningApps {
            if let bid = app.bundleIdentifier {
                runningBundleIDs.insert(bid)
            }
            if let path = app.bundleURL?.resolvingSymlinksInPath().path {
                runningPaths.insert(path)
            }
        }

        var entries: [DockEntry] = []
        var seenPaths = Set<String>()

        func appendApp(url: URL, isSeparatorBefore: Bool) {
            let resolved = url.resolvingSymlinksInPath()
            let path = resolved.path
            guard FileManager.default.fileExists(atPath: path), !seenPaths.contains(path) else { return }
            seenPaths.insert(path)

            let bundle = Bundle(url: resolved)
            let bundleID = bundle?.bundleIdentifier
            let rawName = (bundle?.localizedInfoDictionary?["CFBundleDisplayName"] as? String)
                ?? (bundle?.infoDictionary?["CFBundleDisplayName"] as? String)
                ?? (bundle?.localizedInfoDictionary?["CFBundleName"] as? String)
                ?? (bundle?.infoDictionary?["CFBundleName"] as? String)
                ?? FileManager.default.displayName(atPath: path)
            let name = rawName.hasSuffix(".app") ? String(rawName.dropLast(4)) : rawName
            let isRunning = (bundleID != nil && runningBundleIDs.contains(bundleID!)) || runningPaths.contains(path)

            entries.append(DockEntry(
                name: name,
                url: resolved,
                bundleID: bundleID,
                isRunning: isRunning,
                isSeparatorBefore: isSeparatorBefore
            ))
        }

        // Finder is always first on macOS Dock
        appendApp(url: URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"), isSeparatorBefore: false)

        // Pinned apps from com.apple.dock persistent-apps
        if let dockDefaults = UserDefaults(suiteName: "com.apple.dock"),
           let persistentApps = dockDefaults.array(forKey: "persistent-apps") as? [[String: Any]] {
            for item in persistentApps {
                guard let tileData = item["tile-data"] as? [String: Any],
                      let fileData = tileData["file-data"] as? [String: Any],
                      let urlString = fileData["_CFURLString"] as? String else { continue }
                let url: URL?
                if urlString.hasPrefix("file://") {
                    url = URL(string: urlString)
                } else {
                    url = URL(fileURLWithPath: urlString)
                }
                if let url {
                    appendApp(url: url, isSeparatorBefore: false)
                }
            }
        }

        // Unpinned currently running regular apps after separator
        var addedSeparator = false
        for running in runningApps {
            guard let url = running.bundleURL else { continue }
            let resolvedPath = url.resolvingSymlinksInPath().path
            if seenPaths.contains(resolvedPath) { continue }
            appendApp(url: url, isSeparatorBefore: !addedSeparator)
            if seenPaths.contains(resolvedPath) {
                addedSeparator = true
            }
        }

        return entries
    }
}

private final class MirrorDockItemView: NSView {
    var onClick: ((URL, String?) -> Void)?

    private let appURL: URL
    private let bundleID: String?
    private let iconView = NSImageView()
    private let dotView = NSView()
    private var trackingArea: NSTrackingArea?

    init(name: String, url: URL, bundleID: String?, isRunning: Bool, iconSize: CGFloat) {
        self.appURL = url
        self.bundleID = bundleID
        super.init(frame: .zero)

        wantsLayer = true
        toolTip = name

        let rawIcon = NSWorkspace.shared.icon(forFile: url.path)
        rawIcon.size = NSSize(width: iconSize, height: iconSize)
        iconView.image = rawIcon
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.wantsLayer = true
        iconView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(iconView)

        dotView.wantsLayer = true
        dotView.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.88).cgColor
        dotView.layer?.cornerRadius = 2
        dotView.isHidden = !isRunning
        dotView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(dotView)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: iconSize + 6),
            heightAnchor.constraint(equalToConstant: iconSize + 10),

            iconView.centerXAnchor.constraint(equalTo: centerXAnchor),
            iconView.topAnchor.constraint(equalTo: topAnchor, constant: 1),
            iconView.widthAnchor.constraint(equalToConstant: iconSize),
            iconView.heightAnchor.constraint(equalToConstant: iconSize),

            dotView.centerXAnchor.constraint(equalTo: centerXAnchor),
            dotView.bottomAnchor.constraint(equalTo: bottomAnchor),
            dotView.widthAnchor.constraint(equalToConstant: 4),
            dotView.heightAnchor.constraint(equalToConstant: 4)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        animateScale(1.16)
    }

    override func mouseExited(with event: NSEvent) {
        animateScale(1.0)
    }

    private func animateScale(_ scale: CGFloat) {
        guard let layer = iconView.layer else { return }
        layer.anchorPoint = CGPoint(x: 0.5, y: 0.2)
        layer.position = CGPoint(x: iconView.frame.midX, y: iconView.frame.minY + iconView.frame.height * 0.2)
        let spring = CASpringAnimation(keyPath: "transform.scale")
        spring.fromValue = layer.presentation()?.value(forKeyPath: "transform.scale") ?? 1.0
        spring.toValue = scale
        spring.damping = 17
        spring.stiffness = 340
        spring.duration = spring.settlingDuration
        layer.transform = CATransform3DMakeScale(scale, scale, 1.0)
        layer.add(spring, forKey: "dockHover")
    }

    override func mouseUp(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        if bounds.contains(pt) {
            onClick?(appURL, bundleID)
        }
    }
}
