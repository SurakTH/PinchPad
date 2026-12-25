import AppKit
import Foundation

enum SystemGestureManager {
    static func isBuiltInPinchDisabled() -> Bool {
        let dockVal = readDefaultsInt(domain: "com.apple.dock", key: "showLaunchpadGestureEnabled")
        let fourVal = readDefaultsInt(domain: "com.apple.AppleMultitouchTrackpad", key: "TrackpadFourFingerPinchGesture")
        let fiveVal = readDefaultsInt(domain: "com.apple.AppleMultitouchTrackpad", key: "TrackpadFiveFingerPinchGesture")
        return dockVal == 0 && fourVal == 0 && fiveVal == 0
    }

    static func setBuiltInPinchDisabled(_ disabled: Bool) {
        if disabled {
            writeDefaultsInt(domain: "com.apple.dock", key: "showLaunchpadGestureEnabled", value: 0)
            writeDefaultsInt(domain: "com.apple.AppleMultitouchTrackpad", key: "TrackpadFourFingerPinchGesture", value: 0)
            writeDefaultsInt(domain: "com.apple.AppleMultitouchTrackpad", key: "TrackpadFiveFingerPinchGesture", value: 0)
            writeDefaultsInt(domain: "com.apple.driver.AppleBluetoothMultitouch.trackpad", key: "TrackpadFourFingerPinchGesture", value: 0)
            writeDefaultsInt(domain: "com.apple.driver.AppleBluetoothMultitouch.trackpad", key: "TrackpadFiveFingerPinchGesture", value: 0)
        } else {
            writeDefaultsInt(domain: "com.apple.dock", key: "showLaunchpadGestureEnabled", value: 1)
            writeDefaultsInt(domain: "com.apple.AppleMultitouchTrackpad", key: "TrackpadFourFingerPinchGesture", value: 2)
            writeDefaultsInt(domain: "com.apple.AppleMultitouchTrackpad", key: "TrackpadFiveFingerPinchGesture", value: 2)
            writeDefaultsInt(domain: "com.apple.driver.AppleBluetoothMultitouch.trackpad", key: "TrackpadFourFingerPinchGesture", value: 2)
            writeDefaultsInt(domain: "com.apple.driver.AppleBluetoothMultitouch.trackpad", key: "TrackpadFiveFingerPinchGesture", value: 2)
        }
        activateTrackpadSettings()
        restartDock()
    }

    static func openTrackpadSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Trackpad-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    private static func readDefaultsInt(domain: String, key: String) -> Int? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        proc.arguments = ["read", domain, key]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()
        do {
            try proc.run()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0 else { return nil }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let str = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return Int(str)
        } catch {
            return nil
        }
    }

    private static func writeDefaultsInt(domain: String, key: String, value: Int) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        proc.arguments = ["write", domain, key, "-int", "\(value)"]
        proc.standardOutput = Pipe()
        proc.standardError = Pipe()
        try? proc.run()
        proc.waitUntilExit()
    }

    private static func activateTrackpadSettings() {
        let path = "/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings"
        guard FileManager.default.isExecutableFile(atPath: path) else { return }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: path)
        proc.arguments = ["-u"]
        proc.standardOutput = Pipe()
        proc.standardError = Pipe()
        try? proc.run()
        proc.waitUntilExit()
    }

    private static func restartDock() {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        proc.arguments = ["Dock"]
        proc.standardOutput = Pipe()
        proc.standardError = Pipe()
        try? proc.run()
        proc.waitUntilExit()
    }
}
