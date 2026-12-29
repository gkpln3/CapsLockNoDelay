import Foundation

enum RomanSwitch {
    case off, on, missing, invalid

    static func parse(_ value: String?) -> Self {
        switch value?.trimmingCharacters(in: .whitespacesAndNewlines) {
        case nil: return .missing
        case "0": return .off
        case "1": return .on
        default: return .invalid
        }
    }

    static var current: Self {
        guard let value = UserDefaults.standard.object(forKey: "TISRomanSwitchState") else { return .missing }
        if let number = value as? NSNumber { return parse(number.stringValue) }
        if let text = value as? String { return parse(text) }
        return .invalid
    }
}

enum Mode: String, CaseIterable {
    case automatic = "Automatic"
    case compatibility = "Compatibility"
    case language = "Language: ไทย ↔ English"
}

enum Route {
    case disabled, system, unknown, native, lock, missingPair, language
}

func route(enabled: Bool, mode: Mode, roman: RomanSwitch, pair: Bool) -> Route {
    guard enabled else { return .disabled }
    if roman == .on { return .system }
    if roman == .invalid { return .unknown }
    switch mode {
    case .automatic: return .native
    case .compatibility: return .lock
    case .language: return pair ? .language : .missingPair
    }
}

enum MonitorStatus { case permission, failed, active }

enum Activity: Equatable {
    case disabled, checking, native, permission, waiting, compatibility, language, failed(String)

    var title: String {
        switch self {
        case .disabled: return "Inactive — Disabled"
        case .checking: return "Checking keyboard settings…"
        case .native: return "Active — Native setting (hardware unverified)"
        case .permission: return "Inactive — Allow Input Monitoring"
        case .waiting: return "Inactive — Waiting for a keyboard"
        case .compatibility: return "Active — Compatibility"
        case .language: return "Active — ไทย ↔ English"
        case .failed(let reason): return "Inactive — \(reason)"
        }
    }
}

func monitorStatus(allowed: Bool, start: () -> Bool) -> MonitorStatus {
    guard allowed else { return .permission }
    return start() ? .active : .failed
}

func settingsHint(opened: Bool) -> String? {
    opened ? nil : "Open System Settings → Privacy & Security → Input Monitoring, then choose Retry."
}

struct NativeDelay {
    enum Status { case active, fallback, uncertain }
    var read: () -> String? = { command(["--get", "CapsLockDelayOverride"]) }
    var write: (Int) -> Bool = { command(["--set", "{\"CapsLockDelayOverride\":\($0)}"]) != nil }
    private(set) var owned = false

    mutating func enable() -> Status {
        let initial = read()
        if initial == "0" { return .active }
        if owned && initial != "(null)" {
            guard let value = initial, Int(value) != nil else { return .uncertain }
            owned = false
            return .fallback
        }
        guard initial == "(null)" || initial == "-1" else { return .fallback }
        owned = false
        let accepted = write(0)
        let result = read()
        if result == "0" {
            owned = true
            return .active
        }
        if let value = result, value == "(null)" || Int(value) != nil { return .fallback }
        owned = accepted
        return .uncertain
    }

    mutating func restore() -> Bool {
        guard owned else { return true }
        guard let value = read(), value == "(null)" || Int(value) != nil else { return false }
        if value == "0" {
            guard write(-1), let reset = read(), reset == "-1" || reset == "(null)" else { return false }
        }
        owned = false
        return true
    }

    private static func command(_ arguments: [String]) -> String? {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/hidutil")
        process.arguments = ["property"] + arguments
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
            if process.isRunning { process.terminate() }
        }
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return String(data: output, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
