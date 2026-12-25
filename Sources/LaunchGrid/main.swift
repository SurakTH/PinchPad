import AppKit
import Foundation

if CommandLine.arguments.contains("--dump-catalog") {
    let settings = AppSettings.load()
    let scanner = AppScanner()
    let apps = scanner.scan(includePlayCover: settings.includePlayCover)
    let utilitiesCount = apps.filter(\.isUtility).count
    let playCoverApps = apps.filter(\.isPlayCover)

    print("LaunchGrid Catalog Dump")
    print("Total apps: \(apps.count)")
    print("Utilities (grouped into Other): \(utilitiesCount)")
    print("PlayCover apps (\(playCoverApps.count)): \(playCoverApps.map(\.name).joined(separator: ", "))")
    print("--- Sample Apps ---")
    for app in apps.prefix(15) {
        print("- \(app.name) [\(app.id)] -> \(app.path)")
    }
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
