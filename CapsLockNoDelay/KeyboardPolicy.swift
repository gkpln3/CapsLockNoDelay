import Foundation

enum RomanSwitch {
    case off, on, unknown

    static func parse(_ value: String?) -> Self {
        switch value?.trimmingCharacters(in: .whitespacesAndNewlines) {
        case "0": return .off
        case "1": return .on
        default: return .unknown
        }
    }

    static var current: Self {
        let value = UserDefaults.standard.object(forKey: "TISRomanSwitchState")
        if let number = value as? NSNumber { return parse(number.stringValue) }
        return parse(value as? String)
    }
}

enum Activity {
    case conflict, unknown, missingPair, permission, waiting, unavailable
    case unsupported, selectionFailed, ready

    var title: String {
        switch self {
        case .conflict: return "Turn off macOS Caps Lock switching in Keyboard settings"
        case .unknown: return "Can’t verify Caps Lock switching — turn it off in Keyboard settings"
        case .missingPair: return "Add Thai and English in Keyboard settings"
        case .permission: return "Allow Input Monitoring…"
        case .waiting: return "Waiting for a keyboard"
        case .unavailable: return "Keyboard unavailable — retrying automatically"
        case .unsupported: return "Select a Thai or English keyboard layout"
        case .selectionFailed: return "Switch not confirmed — check your input source"
        case .ready: return "Ready — ไทย ↔ English"
        }
    }
}

func blocker(roman: RomanSwitch, pair: @autoclosure () -> Bool, allowed: @autoclosure () -> Bool) -> Activity? {
    switch roman {
    case .on: return .conflict
    case .unknown: return .unknown
    case .off: break
    }
    guard pair() else { return .missingPair }
    return allowed() ? nil : .permission
}

func settingsHint(opened: Bool) -> String? {
    opened ? nil : "Allow CapsLockNoDelay in System Settings → Privacy & Security → Input Monitoring. Reopen the app if macOS asks."
}
