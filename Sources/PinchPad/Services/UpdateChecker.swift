import AppKit
import Foundation

enum UpdateChecker {
    private struct GitHubRelease: Decodable {
        let tag_name: String
        let html_url: String
        let name: String?
    }

    private static let latestAPIURL = URL(string: "https://api.github.com/repos/SurakTH/PinchPad/releases/latest")!
    private static let releasesPageURL = URL(string: "https://github.com/SurakTH/PinchPad/releases/latest")!
    private static let brewUpgradeCommand = "brew update && brew upgrade --cask SurakTH/pinchpad/pinchpad"

    static func checkForUpdates(currentVersion: String) {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 12
        let session = URLSession(configuration: config)

        var request = URLRequest(url: latestAPIURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("PinchPad/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        let task = session.dataTask(with: request) { data, response, error in
            session.finishTasksAndInvalidate()

            if let error {
                presentError(message: error.localizedDescription)
                return
            }

            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                presentError(message: "GitHub API returned HTTP \(http.statusCode).")
                return
            }

            guard let data,
                  let release = try? JSONDecoder().decode(GitHubRelease.self, from: data) else {
                presentError(message: "Could not read release information from GitHub.")
                return
            }

            let latestVersion = release.tag_name.trimmingCharacters(in: .whitespacesAndNewlines)
            let normalizedLatest = latestVersion.hasPrefix("v") ? String(latestVersion.dropFirst()) : latestVersion
            let normalizedCurrent = currentVersion.hasPrefix("v") ? String(currentVersion.dropFirst()) : currentVersion

            if isVersion(normalizedLatest, newerThan: normalizedCurrent) {
                let targetURL = URL(string: release.html_url) ?? releasesPageURL
                presentUpdateAvailable(current: normalizedCurrent, latest: normalizedLatest, url: targetURL)
            } else {
                presentUpToDate(current: normalizedCurrent)
            }
        }
        task.resume()
    }

    private static func isVersion(_ lhs: String, newerThan rhs: String) -> Bool {
        let a = lhs.split(separator: ".").map { Int($0) ?? 0 }
        let b = rhs.split(separator: ".").map { Int($0) ?? 0 }
        let count = max(a.count, b.count)
        for i in 0..<count {
            let av = i < a.count ? a[i] : 0
            let bv = i < b.count ? b[i] : 0
            if av != bv {
                return av > bv
            }
        }
        return false
    }

    private static func presentUpdateAvailable(current: String, latest: String, url: URL) {
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.alertStyle = .informational
            alert.messageText = "PinchPad v\(latest) is Available"
            alert.informativeText = "You are currently running v\(current). You can download the new release from GitHub or upgrade via Homebrew:\n\n\(brewUpgradeCommand)"
            alert.addButton(withTitle: "Open Release Page")
            alert.addButton(withTitle: "Copy Homebrew Command")
            alert.addButton(withTitle: "Later")

            let response = alert.runModal()
            if response == .alertFirstButtonReturn {
                NSWorkspace.shared.open(url)
            } else if response == .alertSecondButtonReturn {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(brewUpgradeCommand, forType: .string)
            }
        }
    }

    private static func presentUpToDate(current: String) {
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.alertStyle = .informational
            alert.messageText = "You're Up to Date"
            alert.informativeText = "PinchPad v\(current) is currently the latest version."
            alert.addButton(withTitle: "OK")
            alert.runModal()
        }
    }

    private static func presentError(message: String) {
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Unable to Check for Updates"
            alert.informativeText = message
            alert.addButton(withTitle: "Open GitHub Releases")
            alert.addButton(withTitle: "OK")
            if alert.runModal() == .alertFirstButtonReturn {
                NSWorkspace.shared.open(releasesPageURL)
            }
        }
    }
}
