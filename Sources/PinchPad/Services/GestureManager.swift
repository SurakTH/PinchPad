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

    var onGestureUpdate: ((_ direction: Int, _ progress: CGFloat) -> Void)?
    var onGestureEnd: ((_ direction: Int, _ progress: CGFloat, _ velocity: CGFloat) -> Void)?

    private(set) var isEnabled: Bool = false
    private var sleepObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?

    init() {
        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self, self.isEnabled else { return }
            lg_mt_stop()
        }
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
        if let sleepObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(sleepObserver)
        }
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

    func setFilter(allowPinchIn: Bool, allowSpreadOut: Bool) {
        lg_mt_set_filter(allowPinchIn, allowSpreadOut)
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

    fileprivate func handleGesture(phase: Int32, direction: Int32, progress: Float, velocity: Float) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if phase == Int32(LG_GESTURE_PHASE_CHANGED.rawValue) {
                self.onGestureUpdate?(Int(direction), CGFloat(progress))
            } else if phase == Int32(LG_GESTURE_PHASE_ENDED.rawValue) {
                self.onGestureEnd?(Int(direction), CGFloat(progress), CGFloat(velocity))
            }
        }
    }
}

private func gestureCallbackBridge(
    phase: Int32,
    direction: Int32,
    progress: Float,
    velocity: Float,
    context: UnsafeMutableRawPointer?
) {
    guard let context else { return }
    let manager = Unmanaged<GestureManager>.fromOpaque(context).takeUnretainedValue()
    manager.handleGesture(phase: phase, direction: direction, progress: progress, velocity: velocity)
}
