import Foundation

enum LaunchAgentManager {
    static let label = "com.local.pinchpad"

    static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    static var isInstalled: Bool {
        FileManager.default.fileExists(atPath: plistURL.path)
    }

    static func setEnabled(_ enabled: Bool) {
        if enabled {
            installIfNeeded()
        } else {
            removePlist()
        }
    }

    static func installIfNeeded() {
        let rawExec = Bundle.main.executablePath ?? "/Applications/PinchPad.app/Contents/MacOS/PinchPad"
        let executablePath: String
        if rawExec.hasPrefix("/Volumes/") || rawExec.hasPrefix("/private/var/folders/") || rawExec.hasPrefix("/tmp/") {
            let installedPath = "/Applications/PinchPad.app/Contents/MacOS/PinchPad"
            guard FileManager.default.isExecutableFile(atPath: installedPath) else {
                return
            }
            executablePath = installedPath
        } else {
            executablePath = rawExec
        }

        // Only write if missing or executable path changed; never bootout our own running launchd job
        if let existingData = try? Data(contentsOf: plistURL),
           let existing = try? PropertyListSerialization.propertyList(from: existingData, format: nil) as? [String: Any],
           let args = existing["ProgramArguments"] as? [String],
           args.first == executablePath {
            return
        }

        let plist: [String: Any] = [
            "Label": label,
            "ProgramArguments": [executablePath],
            "RunAtLoad": true,
            "KeepAlive": false,
            "ProcessType": "Interactive"
        ]

        let fm = FileManager.default
        let agentsDir = plistURL.deletingLastPathComponent()
        try? fm.createDirectory(at: agentsDir, withIntermediateDirectories: true)

        if let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) {
            try? data.write(to: plistURL, options: .atomic)
        }
    }

    static func removePlist() {
        try? FileManager.default.removeItem(at: plistURL)
    }
}
