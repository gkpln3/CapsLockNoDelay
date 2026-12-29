import Cocoa

var checks = 0
var failures = 0
func check(_ condition: @autoclosure () -> Bool, _ name: String, line: Int = #line) {
    checks += 1
    if !condition() {
        print("FAIL line \(line): \(name)")
        failures += 1
    }
}

func testLocks() {
    var state = false
    var writes = [Bool]()
    var failure: LockFailure?
    var released = 0
    var closed = 0
    let lock = CapsLockManager(io: LockIO(
        match: { failure == .match ? 0 : 8 },
        open: { _ in failure == .open ? nil : 9 },
        release: { if $0 == 8 { released += 1 } },
        close: { if $0 == 9 { closed += 1 } },
        get: { _ in failure == .read ? nil : state },
        set: { _, requested in
            writes.append(requested)
            if failure == .write { return false }
            if failure != .verify { state = requested }
            return true
        }
    ))
    for error in [LockFailure.match, .open, .read, .write] {
        failure = error
        check(lock.completeTap(startedOn: false) == .failure(error), "report \(error)")
    }
    check(released == 3 && closed == 2, "balance resources including failed open")
    failure = nil
    check(lock.completeTap(startedOn: false) == .success(true), "retry from real state")
    check(writes == [true, true], "failed ON must not prime OFF")
    check(lock.completeTap(startedOn: false) == .success(true) && writes.count == 2, "already handled")
    state = false
    check(lock.completeTap(startedOn: true) == .success(false) && writes.count == 2, "external OFF")
    failure = .verify
    check(lock.completeTap(startedOn: false) == .failure(.verify), "ineffective write")
    failure = nil
    state = true
    check(lock.completeTap(startedOn: true) == .success(false) && !state, "short tap off")
    check(released == 8 && closed == 7, "one close and release per successful open")
}

func testEdges() {
    var taps = TapTracker()
    check(!taps.accept(down: false, time: 1), "orphan up")
    check(!taps.accept(down: true, time: 2), "down")
    check(!taps.accept(down: true, time: 2.01), "duplicate down")
    check(taps.accept(down: false, time: 2.03), "short tap")
    check(!taps.accept(down: false, time: 2.03), "duplicate up")
    for t in [2.04, 2.08, 2.12] {
        _ = taps.accept(down: true, time: t)
        check(taps.accept(down: false, time: t + 0.02), "rapid tap")
    }
    _ = taps.accept(down: true, time: 3)
    _ = taps.accept(down: true, time: 3.8)
    check(!taps.accept(down: false, time: 3.81), "hold with repeat")
    _ = taps.accept(down: true, time: 4)
    taps = TapTracker()
    check(!taps.accept(down: false, time: 4.01), "stale release after restart")
}

func testSources() {
    let sources = [Layout(id: "TH", languages: ["th-TH"]), Layout(id: "ABC", languages: ["en"])]
    check(Layout.next(from: "TH", in: sources) == "ABC", "Thai to English")
    check(Layout.next(from: "ABC", in: sources) == "TH", "English to Thai")
    check(Layout.next(from: "DE", in: sources) == nil, "leave unrelated layout alone")
    check(Layout.next(from: "ABC", in: [sources[1]]) == nil, "missing Thai")
    check(Layout.next(from: "ABC", in: [sources[0]]) == nil, "missing English")
    check(Layout.next(from: "TH", in: sources, current: "ABC") == nil, "system switched already")
}

func testPolicy() {
    check(RomanSwitch.parse(nil) == .missing, "missing preference")
    check(RomanSwitch.parse(" 0\n") == .off, "normal")
    check(RomanSwitch.parse("1") == .on, "macOS switches")
    for raw in ["", "-1", "true", "error"] {
        check(RomanSwitch.parse(raw) == .invalid, "invalid \(raw)")
    }
    for mode in Mode.allCases {
        check(route(enabled: false, mode: mode, roman: .off, pair: true) == .disabled, "disabled")
        check(route(enabled: true, mode: mode, roman: .on, pair: true) == .system, "never fight macOS")
        check(route(enabled: true, mode: mode, roman: .invalid, pair: true) == .unknown, "fail closed")
    }
    check(route(enabled: true, mode: .automatic, roman: .missing, pair: false) == .native, "unset default")
    check(route(enabled: true, mode: .compatibility, roman: .off, pair: false) == .lock, "forced fallback")
    check(route(enabled: true, mode: .language, roman: .off, pair: false) == .missingPair, "needs layouts")
    check(route(enabled: true, mode: .language, roman: .off, pair: true) == .language, "explicit switching")
    check(monitorStatus(allowed: false, start: { fatalError() }) == .permission, "revocation")
    check(monitorStatus(allowed: true, start: { false }) == .failed, "registration failure")
    check(monitorStatus(allowed: true, start: { true }) == .active, "retry")
    check(settingsHint(opened: false)?.contains("Input Monitoring") == true, "manual path")
    check(settingsHint(opened: true) == nil, "opened")
}

func testNative() {
    var property: String? = "(null)"
    var writes = [Int]()
    var effective = true
    var native = NativeDelay(read: { property }, write: { value in
        writes.append(value)
        if effective { property = String(value) }
        return true
    })
    check(native.enable() == .active && writes == [0], "apply and read back")
    check(native.enable() == .active && writes == [0], "idempotent")
    property = "(null)"
    check(native.enable() == .active && writes == [0, 0], "recover reset after wake")
    check(native.restore() && writes.last == -1, "disable restores default")
    property = "0"
    check(native.enable() == .active && native.restore() && property == "0", "preserve existing zero")
    property = "250"
    check(native.enable() == .fallback && property == "250", "preserve custom delay")
    property = "-1"
    effective = false
    check(native.enable() == .fallback, "successful command without effect")
    effective = true
    check(native.enable() == .active, "retry")
    property = "100"
    check(native.enable() == .fallback && native.restore() && property == "100", "third party change")
    property = nil
    check(native.enable() == .fallback, "unavailable")
    property = ""
    check(native.enable() == .fallback, "empty output")
    property = "-1"
    check(native.enable() == .active, "prepare restore")
    effective = false
    check(!native.restore(), "restore not confirmed")
    effective = true
    check(native.restore() && property == "-1", "retry restoration")
    check(native.enable() == .active, "enable before external reset")
    property = "-1"
    check(native.enable() == .fallback && property == "-1", "do not undo external reset")
    var uncertain = NativeDelay(read: { property }, write: { _ in property = nil; return true })
    check(uncertain.enable() == .uncertain && !uncertain.restore(), "do not start both handlers")
    property = "-1"
    var rejected = NativeDelay(read: { property }, write: { _ in false })
    check(rejected.enable() == .fallback && !rejected.owned, "failed command")
    var partial = NativeDelay(read: { property }, write: { value in
        property = String(value)
        return value != 0
    })
    check(partial.enable() == .active && partial.owned, "failed command changed live value")
    check(partial.restore() && property == "-1", "undo confirmed partial write")
}

func testSession() {
    var state = false
    var writes = 0
    let lock = CapsLockManager(io: LockIO(
        match: { 1 }, open: { _ in 2 }, release: { _ in }, close: { _ in },
        get: { _ in state }, set: { _, next in writes += 1; state = next; return true }
    ))
    let session = TapSession(lock: lock)
    check(session.reset() == nil, "arm with live state")
    func tap(_ time: Double, duration: Double = 0.02) {
        for down in [true, true, false, false] {
            let error = session.edge(down: down, time: down ? time : time + duration)
            check(error == nil, "no edge failure")
        }
    }
    tap(1)
    check(state && writes == 1, "one write on short tap")
    state = false
    tap(1.04)
    check(!state && writes == 1, "system released lock before callback")
    tap(1.08)
    check(state && writes == 2, "next rapid tap")
    _ = session.edge(down: true, time: 2)
    state = false
    _ = session.edge(down: false, time: 2.02)
    check(!state && writes == 2, "system handled during press")
    tap(3, duration: 0.5)
    check(!state && writes == 2, "hold delegated")
    _ = session.edge(down: true, time: 4)
    _ = session.reset()
    _ = session.edge(down: false, time: 4.01)
    check(writes == 2, "reconnect invalidates pending press")
}

func testMenu() {
    check(Activity.disabled.title == "Inactive — Disabled", "no activation on launch")
    check(Activity.native.title.contains("unverified"), "no claim of hardware success")
    check(Activity.permission.title.contains("Input Monitoring"), "actionable permission status")
    check(Activity.compatibility.title.contains("Active"), "monitor confirmed")
    check(Activity.failed("Retry").title == "Inactive — Retry", "recoverable failure")
    check(Activity.language.title.contains("ไทย"), "explicit language mode")
    check(Activity.waiting.title.hasPrefix("Inactive"), "no keyboard attached")
}

func testLanguageTaps() {
    var current = "TH"
    var selections = [String]()
    let sources = [Layout(id: "TH", languages: ["th"]), Layout(id: "ABC", languages: ["en"])]
    let session = TapSession(lock: nil, currentSource: { current }, switchSource: { start in
        guard let next = Layout.next(from: start, in: sources) else { return false }
        selections.append(next)
        current = next
        return true
    })
    for time in [1.0, 1.05] {
        _ = session.edge(down: true, time: time)
        _ = session.edge(down: true, time: time + 0.01)
        check(session.edge(down: false, time: time + 0.02) == nil, "language tap")
        _ = session.edge(down: false, time: time + 0.03)
    }
    check(selections == ["ABC", "TH"], "one selection per tap")
    _ = session.edge(down: true, time: 2)
    current = "ABC"
    _ = session.edge(down: false, time: 2.05)
    _ = session.edge(down: true, time: 3)
    _ = session.edge(down: false, time: 3.5)
    check(selections.count == 2, "system switch and hold are left alone")
    current = "other"
    _ = session.edge(down: true, time: 4)
    check(session.edge(down: false, time: 4.02)?.contains("Retry") == true, "language retry")
}

testLanguageTaps()
testMenu()
testSession()
testSources()
testPolicy()
testNative()
testLocks()
testEdges()
print("\(checks) checks, \(failures) failures")
exit(failures == 0 ? 0 : 1)
