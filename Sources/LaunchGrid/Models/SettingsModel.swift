import Foundation

struct AppSettings: Codable {
    var columns: Int = 7
    var rows: Int = 5
    var enableTrackpadPinch: Bool = true
    var pinchSensitivity: Float = 0.22
    var includePlayCover: Bool = true
    var launchAtLogin: Bool = true

    var pageCapacity: Int {
        max(1, columns * rows)
    }

    static var supportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return base.appendingPathComponent("LaunchGrid", isDirectory: true)
    }

    static var fileURL: URL {
        supportDirectory.appendingPathComponent("settings.json")
    }

    static func load() -> AppSettings {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) else {
            return AppSettings()
        }
        return decoded
    }

    func save() {
        let fm = FileManager.default
        try? fm.createDirectory(at: Self.supportDirectory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(self) {
            try? data.write(to: Self.fileURL, options: .atomic)
        }
    }
}
