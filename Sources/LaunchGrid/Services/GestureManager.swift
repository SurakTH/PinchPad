import AppKit
import CMultitouch
import Foundation

final class GestureManager {
    enum Status {
        case active(deviceCount: Int)
        case disabled
        case unavailable
        case noTrackpad

        var displayText: String {
            switch self {
            case .active(let count):
                return "Trackpad Pinch: Active (\(count) device\(count == 1 ? "" : "s"))"
            case .disabled:
                return "Trackpad Pinch: Disabled"
            case .unavailable:
                return "Trackpad Pinch: Unavailable"
            case .noTrackpad:
                return "Trackpad Pinch: No Trackpad / Permission Needed"
            }
        }
    }

    var onPinchIn: (() -> Void)?
    var onSpreadOut: (() -> Void)?

    private(set) var isEnabled: Bool = false
    private var wakeObserver: NSObjectProtocol?

    init() {
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self, self.isEnabled else { return }
            _ = lg_mt_restart()
        }
    }

    deinit {
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
        stop()
    }

    func start(sensitivity: Float) {
        isEnabled = true
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        _ = lg_mt_start(gestureCallbackBridge, ctx, sensitivity)
    }

    func stop() {
        isEnabled = false
        lg_mt_stop()
    }

    func updateSensitivity(_ sensitivity: Float) {
        lg_mt_set_sensitivity(sensitivity)
    }

    func currentStatus() -> Status {
        if !isEnabled {
            return .disabled
        }
        if !lg_mt_is_available() {
            return .unavailable
        }
        let count = Int(lg_mt_device_count())
        if count <= 0 {
            return .noTrackpad
        }
        return .active(deviceCount: count)
    }

    fileprivate func handleGesture(rawType: Int32) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if rawType == Int32(LG_GESTURE_PINCH_IN.rawValue) {
                self.onPinchIn?()
            } else if rawType == Int32(LG_GESTURE_SPREAD_OUT.rawValue) {
                self.onSpreadOut?()
            }
        }
    }
}

private func gestureCallbackBridge(gestureType: Int32, context: UnsafeMutableRawPointer?) {
    guard let context else { return }
    let manager = Unmanaged<GestureManager>.fromOpaque(context).takeUnretainedValue()
    manager.handleGesture(rawType: gestureType)
}
