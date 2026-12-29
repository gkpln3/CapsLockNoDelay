import Cocoa
import IOKit.hid

final class TapSession {
    private let lock: CapsLockManager?
    private let currentSource: () -> String?
    private let switchSource: (String) -> Bool
    private var before: Bool?
    private var layout: String?
    private var taps = TapTracker()

    init(lock: CapsLockManager?, currentSource: @escaping () -> String? = { InputSourceManager.current },
         switchSource: @escaping (String) -> Bool = InputSourceManager.completeTap) {
        self.lock = lock
        self.currentSource = currentSource
        self.switchSource = switchSource
    }

    func reset() -> String? {
        taps = TapTracker()
        layout = nil
        return refreshLock()
    }

    func refreshLock() -> String? {
        guard taps.pressedAt == nil, let lock = lock else { return nil }
        return record(lock.read())
    }

    private func record(_ result: Result<Bool, LockFailure>) -> String? {
        switch result {
        case .success(let current):
            before = current
            return nil
        case .failure(let error):
            before = nil
            return "Caps Lock \(error) failed. Choose Retry."
        }
    }

    func edge(down: Bool, time: TimeInterval) -> String? {
        let wasDown = taps.pressedAt != nil
        let short = taps.accept(down: down, time: time)
        if down && !wasDown && taps.pressedAt != nil && lock == nil {
            layout = currentSource()
        }
        guard !down && wasDown && taps.pressedAt == nil else { return nil }
        defer { layout = nil }
        guard short else { return refreshLock() }
        if let lock = lock {
            guard let start = before else { return refreshLock() }
            return record(lock.completeTap(startedOn: start))
        }
        if let start = layout, let current = currentSource(), current != start { return nil }
        guard let start = layout, switchSource(start) else {
            return "Select Thai or English under Input Sources, then Retry."
        }
        return nil
    }
}

final class KeyboardMonitor {
    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, 0)
    private var active = false
    private let session: TapSession
    private let valid: () -> Bool
    private let failure: (String) -> Void
    private var clock = mach_timebase_info_data_t()

    var hasKeyboard: Bool {
        guard let devices = IOHIDManagerCopyDevices(manager) else { return false }
        return CFSetGetCount(devices) > 0
    }

    init(session: TapSession, valid: @escaping () -> Bool, failure: @escaping (String) -> Void) {
        self.session = session
        self.valid = valid
        self.failure = failure
    }

    func start() -> Bool {
        guard mach_timebase_info(&clock) == KERN_SUCCESS else { return false }
        IOHIDManagerSetDeviceMatching(manager, [
            kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop,
            kIOHIDDeviceUsageKey: kHIDUsage_GD_Keyboard
        ] as CFDictionary)
        IOHIDManagerSetInputValueMatching(manager, [
            kIOHIDElementUsagePageKey: kHIDPage_KeyboardOrKeypad,
            kIOHIDElementUsageKey: kHIDUsage_KeyboardCapsLock
        ] as CFDictionary)
        guard IOHIDManagerOpen(manager, 0) == kIOReturnSuccess else {
            IOHIDManagerClose(manager, 0)
            return false
        }
        let context = Unmanaged.passUnretained(self).toOpaque()
        let changed: IOHIDDeviceCallback = { context, status, _, _ in
            guard let context = context else { return }
            let monitor = Unmanaged<KeyboardMonitor>.fromOpaque(context).takeUnretainedValue()
            guard monitor.active else { return }
            if status != kIOReturnSuccess { monitor.failure("Keyboard unavailable. Choose Retry.") }
            else if let error = monitor.session.reset() { monitor.failure(error) }
        }
        IOHIDManagerRegisterDeviceMatchingCallback(manager, changed, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, changed, context)
        IOHIDManagerRegisterInputValueCallback(manager, { context, status, _, value in
            guard let context = context else { return }
            let monitor = Unmanaged<KeyboardMonitor>.fromOpaque(context).takeUnretainedValue()
            monitor.receive(status, value)
        }, context)
        IOHIDManagerSetDispatchQueue(manager, .main)
        IOHIDManagerSetCancelHandler(manager) { [self] in IOHIDManagerClose(manager, 0) }
        active = true
        IOHIDManagerActivate(manager)
        return true
    }

    private func receive(_ status: IOReturn, _ value: IOHIDValue) {
        guard active, valid() else { return }
        guard status == kIOReturnSuccess else { return failure("Input unavailable. Choose Retry.") }
        let element = IOHIDValueGetElement(value)
        guard IOHIDElementGetUsagePage(element) == kHIDPage_KeyboardOrKeypad,
              IOHIDElementGetUsage(element) == kHIDUsage_KeyboardCapsLock else { return }
        let time = Double(IOHIDValueGetTimeStamp(value)) * Double(clock.numer) / Double(clock.denom) / 1e9
        if let error = session.edge(down: IOHIDValueGetIntegerValue(value) != 0, time: time) {
            failure(error)
        }
    }

    func refresh() {
        if active, let error = session.refreshLock() { failure(error) }
    }

    func stop() {
        guard active else { return }
        active = false
        IOHIDManagerCancel(manager)
    }
}
