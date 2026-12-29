import Cocoa
import IOKit.hid

final class KeyboardSession {
    private struct Key {
        var stamp: UInt64
        var down = false
    }

    private var keyboards = [UInt: Key]()
    private var onPress: (() -> Void)?
    var hasKeyboard: Bool { !keyboards.isEmpty }
    var active: Bool { onPress != nil }

    init(onPress: @escaping () -> Void) {
        self.onPress = onPress
    }

    func connect(_ device: UInt, since stamp: UInt64) {
        guard active, keyboards[device] == nil else { return }
        keyboards[device] = Key(stamp: stamp)
    }

    func disconnect(_ device: UInt) {
        keyboards.removeValue(forKey: device)
    }

    func receive(device: UInt, value: Int, stamp: UInt64) {
        guard var key = keyboards[device], stamp > key.stamp,
              value == 0 || value == 1 else { return }
        let firstDown = value == 1 && !key.down
        key.stamp = stamp
        key.down = value == 1
        keyboards[device] = key
        if firstDown { onPress?() }
    }

    func stop() {
        onPress = nil
        keyboards.removeAll()
    }
}

final class KeyboardMonitor {
    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, 0)
    private let session: KeyboardSession
    private let changed: () -> Void
    private let failure: () -> Void
    var hasKeyboard: Bool { session.hasKeyboard }

    init(onPress: @escaping () -> Void, changed: @escaping () -> Void, failure: @escaping () -> Void) {
        session = KeyboardSession(onPress: onPress)
        self.changed = changed
        self.failure = failure
    }

    func start() -> Bool {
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
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { context, status, _, device in
            guard let context = context else { return }
            let monitor = Unmanaged<KeyboardMonitor>.fromOpaque(context).takeUnretainedValue()
            monitor.deviceChanged(status, device, connected: true)
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { context, status, _, device in
            guard let context = context else { return }
            let monitor = Unmanaged<KeyboardMonitor>.fromOpaque(context).takeUnretainedValue()
            monitor.deviceChanged(status, device, connected: false)
        }, context)
        IOHIDManagerRegisterInputValueCallback(manager, { context, status, _, value in
            guard let context = context else { return }
            let monitor = Unmanaged<KeyboardMonitor>.fromOpaque(context).takeUnretainedValue()
            monitor.receive(status, value)
        }, context)
        IOHIDManagerSetDispatchQueue(manager, .main)
        IOHIDManagerSetCancelHandler(manager) { [self] in IOHIDManagerClose(manager, 0) }
        IOHIDManagerActivate(manager)
        return true
    }

    private func deviceChanged(_ status: IOReturn, _ device: IOHIDDevice, connected: Bool) {
        guard session.active else { return }
        guard status == kIOReturnSuccess else { return failure() }
        let id = UInt(bitPattern: Unmanaged.passUnretained(device).toOpaque())
        if connected { session.connect(id, since: mach_absolute_time()) }
        else { session.disconnect(id) }
        changed()
    }

    private func receive(_ status: IOReturn, _ value: IOHIDValue) {
        guard session.active else { return }
        guard status == kIOReturnSuccess else { return failure() }
        let element = IOHIDValueGetElement(value)
        guard IOHIDElementGetUsagePage(element) == kHIDPage_KeyboardOrKeypad,
              IOHIDElementGetUsage(element) == kHIDUsage_KeyboardCapsLock else { return }
        let device = IOHIDElementGetDevice(element)
        let stamp = IOHIDValueGetTimeStamp(value)
        guard stamp <= mach_absolute_time() else { return }
        session.receive(device: UInt(bitPattern: Unmanaged.passUnretained(device).toOpaque()),
                        value: IOHIDValueGetIntegerValue(value), stamp: stamp)
    }

    func stop() {
        guard session.active else { return }
        session.stop()
        IOHIDManagerCancel(manager)
    }
}
