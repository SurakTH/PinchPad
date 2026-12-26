import Foundation

struct AppSettings: Codable {
    enum CloseGestureMode: String, Codable, CaseIterable {
        case spread = "Spread 4 fingers to close"
        case pinchAgain = "Pinch 4 fingers again to close (avoids Show Desktop)"
    }

    enum SearchArrowKeyMode: String, Codable, CaseIterable {
        case navigateApps = "Select apps in search results (⌥+←/→ moves cursor)"
        case moveCursor = "Move text cursor in Search box"
    }

    enum VerticalScrollPageMode: String, Codable, CaseIterable {
        case mouseWheelOnly = "Mouse wheel only (Recommended)"
        case mouseAndTrackpad = "Mouse wheel & Trackpad"
        case off = "Off (horizontal swipe only)"
    }

    struct GlobalShortcut: Codable, Equatable {
        var keyCode: UInt32
        var carbonModifiers: UInt32
        var displayString: String
    }

    var columns: Int = 7
    var rows: Int = 5
    var iconScale: Double = 1.0
    var hideMenuBarAndDock: Bool = false
    var enableTrackpadPinch: Bool = true
    var closeGestureMode: CloseGestureMode = .spread
    var pinchSensitivity: Float = 0.22
    var searchArrowKeyMode: SearchArrowKeyMode = .navigateApps
    var verticalScrollPageMode: VerticalScrollPageMode = .mouseWheelOnly
    var globalShortcut: GlobalShortcut? = nil
    var scanHomeContainers: Bool = true
    var customFolders: [String] = []
    var launchAtLogin: Bool = true

    enum CodingKeys: String, CodingKey {
        case columns
        case rows
        case iconScale
        case hideMenuBarAndDock
        case enableTrackpadPinch
        case closeGestureMode
        case pinchSensitivity
        case searchArrowKeyMode
        case verticalScrollPageMode
        case globalShortcut
        case scanHomeContainers
        case customFolders
        case launchAtLogin
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        columns = try c.decodeIfPresent(Int.self, forKey: .columns) ?? 7
        rows = try c.decodeIfPresent(Int.self, forKey: .rows) ?? 5
        iconScale = try c.decodeIfPresent(Double.self, forKey: .iconScale) ?? 1.0
        hideMenuBarAndDock = try c.decodeIfPresent(Bool.self, forKey: .hideMenuBarAndDock) ?? false
        enableTrackpadPinch = try c.decodeIfPresent(Bool.self, forKey: .enableTrackpadPinch) ?? true
        closeGestureMode = try c.decodeIfPresent(CloseGestureMode.self, forKey: .closeGestureMode) ?? .spread
        pinchSensitivity = try c.decodeIfPresent(Float.self, forKey: .pinchSensitivity) ?? 0.22
        searchArrowKeyMode = try c.decodeIfPresent(SearchArrowKeyMode.self, forKey: .searchArrowKeyMode) ?? .navigateApps
        verticalScrollPageMode = try c.decodeIfPresent(VerticalScrollPageMode.self, forKey: .verticalScrollPageMode) ?? .mouseWheelOnly
        globalShortcut = try c.decodeIfPresent(GlobalShortcut.self, forKey: .globalShortcut)
        scanHomeContainers = try c.decodeIfPresent(Bool.self, forKey: .scanHomeContainers) ?? true
        customFolders = try c.decodeIfPresent([String].self, forKey: .customFolders) ?? []
        launchAtLogin = try c.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? true
    }

    var pageCapacity: Int {
        max(1, columns * rows)
    }

    static var supportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return base.appendingPathComponent("PinchPad", isDirectory: true)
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
