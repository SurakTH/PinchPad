import AppKit
import Carbon.HIToolbox

final class HotKeyManager {
    var onTriggered: (() -> Void)?

    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private let signature: OSType = 0x50504144 // "PPAD"
    private let hotKeyIDValue: UInt32 = 1

    deinit {
        unregister()
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
            eventHandlerRef = nil
        }
    }

    func register(_ shortcut: AppSettings.GlobalShortcut?) {
        unregister()
        guard let shortcut else { return }

        installHandlerIfNeeded()

        let hotKeyID = EventHotKeyID(signature: signature, id: hotKeyIDValue)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            shortcut.keyCode,
            shortcut.carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        if status == noErr {
            hotKeyRef = ref
        }
    }

    func unregister() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
    }

    private func installHandlerIfNeeded() {
        guard eventHandlerRef == nil else { return }
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        var handler: EventHandlerRef?
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData -> OSStatus in
                guard let userData, let event else { return OSStatus(eventNotHandledErr) }
                var hkID = EventHotKeyID()
                let err = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hkID
                )
                guard err == noErr else { return OSStatus(eventNotHandledErr) }
                let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
                if hkID.signature == manager.signature && hkID.id == manager.hotKeyIDValue {
                    DispatchQueue.main.async {
                        manager.onTriggered?()
                    }
                    return noErr
                }
                return OSStatus(eventNotHandledErr)
            },
            1,
            &eventType,
            selfPtr,
            &handler
        )
        if status == noErr {
            eventHandlerRef = handler
        }
    }

    static func captureShortcut(from event: NSEvent) -> AppSettings.GlobalShortcut? {
        let keyCode = event.keyCode
        // Ignore pure modifier keys or Escape
        if keyCode == 53 { return nil }

        let flags = event.modifierFlags.intersection([.control, .option, .shift, .command])
        let isFunctionKey = functionKeyNames[keyCode] != nil
        let hasPrimaryModifier = flags.contains(.command) || flags.contains(.option) || flags.contains(.control)

        // Require at least one primary modifier for non-function keys so users cannot accidentally bind plain letters
        guard isFunctionKey || hasPrimaryModifier else {
            return nil
        }

        var carbonMods: UInt32 = 0
        var display = ""
        if flags.contains(.control) {
            carbonMods |= UInt32(controlKey)
            display += "⌃"
        }
        if flags.contains(.option) {
            carbonMods |= UInt32(optionKey)
            display += "⌥"
        }
        if flags.contains(.shift) {
            carbonMods |= UInt32(shiftKey)
            display += "⇧"
        }
        if flags.contains(.command) {
            carbonMods |= UInt32(cmdKey)
            display += "⌘"
        }

        guard let keyLabel = keyDisplayName(for: keyCode, event: event) else {
            return nil
        }
        display += keyLabel

        return AppSettings.GlobalShortcut(
            keyCode: UInt32(keyCode),
            carbonModifiers: carbonMods,
            displayString: display
        )
    }

    private static let functionKeyNames: [UInt16: String] = [
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
        98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
        105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18", 80: "F19"
    ]

    private static let specialKeyNames: [UInt16: String] = [
        49: "Space",
        36: "↩",
        48: "⇥",
        51: "⌫",
        117: "⌦",
        123: "←",
        124: "→",
        125: "↓",
        126: "↑",
        115: "Home",
        119: "End",
        116: "PgUp",
        121: "PgDn"
    ]

    private static let ansiKeyNames: [UInt16: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
        11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T",
        18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9", 26: "7",
        27: "-", 28: "8", 29: "0", 30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P",
        37: "L", 38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/", 45: "N",
        46: "M", 47: ".", 50: "`"
    ]

    private static func keyDisplayName(for keyCode: UInt16, event: NSEvent) -> String? {
        if let fn = functionKeyNames[keyCode] {
            return fn
        }
        if let special = specialKeyNames[keyCode] {
            return special
        }
        if let ansi = ansiKeyNames[keyCode] {
            return ansi
        }
        if let raw = event.charactersIgnoringModifiers?.trimmingCharacters(in: .whitespacesAndNewlines),
           !raw.isEmpty {
            let upper = raw.uppercased()
            if upper.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) && !($0.value >= 0xF700 && $0.value <= 0xF8FF) }) {
                return upper
            }
        }
        return nil
    }
}
