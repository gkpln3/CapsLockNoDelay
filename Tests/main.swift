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

func testPresses() {
    var current: String? = "TH"
    var requests = [String]()
    var reads = 0
    let sources = InputSourceManager(current: { reads += 1; return current })
    func layout(_ id: String, _ language: String) -> Layout {
        Layout(id: id, languages: [language], select: {
            requests.append(id)
            current = id
            return true
        })
    }
    sources.update([layout("TH", "th-TH"), layout("ABC", "en-US")])
    let session = KeyboardSession { _ = sources.switchLanguage() }
    session.connect(1, since: 10)
    session.receive(device: 1, value: 0, stamp: 11)
    session.receive(device: 1, value: 1, stamp: 10)
    session.receive(device: 1, value: 2, stamp: 12)
    session.receive(device: 2, value: 1, stamp: 13)
    check(reads == 0, "orphan up, stale down, invalid value and unknown keyboard")
    session.receive(device: 1, value: 1, stamp: 14)
    check(requests == ["ABC"] && current == "ABC", "first simulated character sees English before up")
    let initialReads = reads
    session.connect(1, since: 15)
    session.connect(2, since: 15)
    session.receive(device: 1, value: 1, stamp: 16)
    session.receive(device: 1, value: 0, stamp: 16)
    session.receive(device: 1, value: 0, stamp: 13)
    session.receive(device: 1, value: 1, stamp: 1_000_000)
    check(reads == initialReads, "repeat, duplicate attach and long hold do no source work")
    session.receive(device: 2, value: 1, stamp: 17)
    check(requests == ["ABC", "TH"] && current == "TH", "independent down sees Thai before either release")
    session.disconnect(2)
    session.receive(device: 2, value: 1, stamp: 18)
    session.receive(device: 1, value: 1, stamp: 1_000_001)
    session.connect(2, since: 20)
    session.receive(device: 2, value: 1, stamp: 19)
    session.receive(device: 2, value: 0, stamp: 21)
    check(requests.count == 2, "removal and stale callbacks cannot rearm another keyboard")
    session.receive(device: 2, value: 1, stamp: 22)
    check(requests.last == "ABC" && requests.count == 3, "reconnected keyboard rearmed")
    current = "TH"
    session.receive(device: 1, value: 0, stamp: 1_000_002)
    session.receive(device: 1, value: 0, stamp: 1_000_003)
    check(current == "TH" && requests.count == 3, "release leaves external change alone")
    for i: UInt64 in 0..<20 {
        let t = 1_000_004 + 2 * i
        session.receive(device: 1, value: 1, stamp: t)
        check(current == (i % 2 == 0 ? "ABC" : "TH"), "rapid press uses current language")
        session.receive(device: 1, value: 0, stamp: t + 1)
        session.receive(device: 1, value: 1, stamp: t)
    }
    check(requests.count == 23, "every fast press handled exactly once")
    session.stop()
    session.connect(1, since: 1)
    session.receive(device: 1, value: 1, stamp: 2_000_000)
    check(requests.count == 23 && !session.hasKeyboard, "late callbacks after stop ignored")
}

func testSources() {
    var current: String? = "TH"
    var requests = [String]()
    var accept = false
    var confirm = false
    let sources = InputSourceManager(current: { current })
    let thai = Layout(id: "TH", languages: ["th", "en"], select: { current = "TH"; return true })
    let other = Layout(id: "DE", languages: ["de", "en"], select: { fatalError() })
    let english = Layout(id: "ABC", languages: ["en"], select: {
        requests.append("ABC")
        if accept { current = confirm ? "ABC" : nil }
        return accept
    })
    let us = Layout(id: "US", languages: ["en-US"], select: {
        requests.append("US")
        current = "US"
        return true
    })
    sources.update([thai, other])
    check(!sources.hasPair && sources.switchLanguage() == .missingPair, "secondary language is not a layout")
    sources.update([thai, english, us, other])
    check(sources.hasPair, "enabled pair")
    current = "DE"
    check(sources.switchLanguage() == .unsupported && requests.isEmpty, "unrelated source")
    current = nil
    check(sources.switchLanguage() == .unsupported && requests.isEmpty, "unreadable current")
    current = "TH"
    var result: Activity?
    let session = KeyboardSession { result = sources.switchLanguage() }
    session.connect(1, since: 1)
    session.receive(device: 1, value: 1, stamp: 2)
    check(result == .selectionFailed && requests == ["ABC"], "rejected; never try a second layout")
    accept = true
    session.receive(device: 1, value: 1, stamp: 3)
    session.receive(device: 1, value: 0, stamp: 4)
    check(requests.count == 1, "failure does not rearm until release")
    session.receive(device: 1, value: 1, stamp: 5)
    check(result == .selectionFailed && requests.count == 2, "missing readback does not retry")
    session.receive(device: 1, value: 0, stamp: 6)
    current = "TH"
    confirm = true
    session.receive(device: 1, value: 1, stamp: 7)
    check(result == .ready && requests.count == 3, "next genuine down retries")
    sources.update([thai, us])
    check(sources.switchLanguage() == .unsupported, "removed source cannot trigger")
    current = "TH"
    check(sources.switchLanguage() == .ready && requests.last == "US", "target replaced without stale selection")
    sources.update([])
    check(!sources.hasPair && sources.switchLanguage() == .missingPair, "cleared pair")
}

func testPolicy() {
    check(RomanSwitch.parse(" 0\n") == .off, "explicit off")
    check(RomanSwitch.parse("1") == .on, "macOS owns switching")
    for value: String? in [nil, "", "-1", "true", "error"] {
        check(RomanSwitch.parse(value) == .unknown, "unreadable preference fails closed")
    }
    check(blocker(roman: .on, pair: true, allowed: true) == .conflict, "system guard")
    check(blocker(roman: .unknown, pair: true, allowed: true) == .unknown, "setting guard")
    check(blocker(roman: .off, pair: false, allowed: true) == .missingPair, "pair guard")
    check(blocker(roman: .off, pair: true, allowed: false) == .permission, "revoked")
    check(blocker(roman: .off, pair: true, allowed: true) == nil, "automatically start when safe")
    var permissionChecks = 0
    func permission() -> Bool { permissionChecks += 1; return true }
    _ = blocker(roman: .unknown, pair: true, allowed: permission())
    _ = blocker(roman: .on, pair: true, allowed: permission())
    _ = blocker(roman: .off, pair: false, allowed: permission())
    check(permissionChecks == 0, "inactive configurations skip even preflight")
    check(Activity.permission.title.contains("Input Monitoring"), "permission recovery")
    check(Activity.conflict.title.contains("Caps Lock"), "conflict instructions")
    check(Activity.ready.title.contains("ไทย"), "language status")
    check(Activity.waiting.title.contains("keyboard"), "waiting for device")
    check(settingsHint(opened: false)?.contains("Input Monitoring") == true, "manual path")
    check(settingsHint(opened: false)?.contains("Retry") == false, "no removed Retry command in manual steps")
    check(!Activity.unavailable.title.contains("Retry"), "keyboard recovery is automatic")
    check(settingsHint(opened: true) == nil, "opened")
}

func testMenu() {
    let app = AppDelegate()
    let menu = NSMenu()
    app.menuNeedsUpdate(menu)
    app.menuNeedsUpdate(menu)
    let titles = menu.items.filter { !$0.isSeparatorItem }.map { $0.title }
    check(titles == [Activity.waiting.title, "Quit CapsLockNoDelay"], "start without Enable or a saved mode: \(titles)")
    check(menu.items.last?.keyEquivalent == "q", "Quit remains available")
}

testMenu()
testPresses()
testSources()
testPolicy()
print("\(checks) checks, \(failures) failures")
exit(failures == 0 ? 0 : 1)
