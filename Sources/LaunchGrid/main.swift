import AppKit
import Foundation

if CommandLine.arguments.contains("--dump-catalog") {
    let settings = AppSettings.load()
    let scanner = AppScanner()
    let apps = scanner.scan(
        scanHomeContainers: settings.scanHomeContainers,
        customFolders: settings.customFolders
    )
    let utilitiesCount = apps.filter(\.isUtility).count
    let homePrefix = FileManager.default.homeDirectoryForCurrentUser.path
    let homeApps = apps.filter { $0.path.hasPrefix(homePrefix) }

    print("LaunchGrid Catalog Dump")
    print("Total apps: \(apps.count)")
    print("Utilities (grouped into Other): \(utilitiesCount)")
    print("Home apps (\(homeApps.count)): \(homeApps.map(\.name).joined(separator: ", "))")
    print("--- Sample Apps ---")
    for app in apps.prefix(15) {
        print("- \(app.name) [\(app.id)] -> \(app.path)")
    }
    exit(0)
}

if CommandLine.arguments.contains("--check-dock") {
    for (idx, screen) in NSScreen.screens.enumerated() {
        let visible = OverlayWindowController.isSystemDockVisible(on: screen)
        print("Screen \(idx) frame=\(screen.frame) visibleFrame=\(screen.visibleFrame) isSystemDockVisible=\(visible)")
    }
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
