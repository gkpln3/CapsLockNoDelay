import Cocoa

enum LockFailure: Error {
    case match, open, read, write, verify
}

struct LockIO {
    let match: () -> io_service_t
    let open: (io_service_t) -> io_connect_t?
    let release: (io_service_t) -> Void
    let close: (io_connect_t) -> Void
    let get: (io_connect_t) -> Bool?
    let set: (io_connect_t, Bool) -> Bool

    static let system = LockIO(
        match: { IOServiceGetMatchingService(0, IOServiceMatching(kIOHIDSystemClass)) },
        open: { service in
            var connection: io_connect_t = 0
            guard IOServiceOpen(service, mach_task_self_, UInt32(kIOHIDParamConnectType),
                                &connection) == KERN_SUCCESS else { return nil }
            return connection
        },
        release: { IOObjectRelease($0) },
        close: { IOServiceClose($0) },
        get: { connection in
            var state = false
            guard IOHIDGetModifierLockState(connection, Int32(kIOHIDCapsLockState),
                                            &state) == KERN_SUCCESS else { return nil }
            return state
        },
        set: { IOHIDSetModifierLockState($0, Int32(kIOHIDCapsLockState), $1) == KERN_SUCCESS }
    )
}

struct CapsLockManager {
    var io = LockIO.system

    func read() -> Result<Bool, LockFailure> {
        withLock { _, current in .success(current) }
    }

    func completeTap(startedOn: Bool) -> Result<Bool, LockFailure> {
        withLock { connection, current in
            guard current == startedOn else { return .success(current) }
            guard io.set(connection, !current) else { return .failure(.write) }
            guard io.get(connection) == !current else { return .failure(.verify) }
            return .success(!current)
        }
    }

    private func withLock(_ action: (io_connect_t, Bool) -> Result<Bool, LockFailure>) -> Result<Bool, LockFailure> {
        let service = io.match()
        guard service != 0 else { return .failure(.match) }
        defer { io.release(service) }
        guard let connection = io.open(service) else { return .failure(.open) }
        defer { io.close(connection) }
        guard let current = io.get(connection) else { return .failure(.read) }
        return action(connection, current)
    }
}

struct TapTracker {
    private(set) var pressedAt: TimeInterval?
    private var lastRelease: TimeInterval = -.infinity

    mutating func accept(down: Bool, time: TimeInterval) -> Bool {
        guard time > lastRelease else { return false }
        if down {
            if pressedAt == nil { pressedAt = time }
            return false
        }
        guard let start = pressedAt, time >= start else { return false }
        pressedAt = nil
        lastRelease = time
        return time - start < 0.18
    }
}
