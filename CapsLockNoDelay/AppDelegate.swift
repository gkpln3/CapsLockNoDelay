import Cocoa
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let defaults = UserDefaults.standard
    private var enabled: Bool {
        get { defaults.bool(forKey: "enabled") }
        set { defaults.set(newValue, forKey: "enabled") }
    }
    private var mode: Mode {
        get { Mode(rawValue: defaults.string(forKey: "mode") ?? "") ?? .automatic }
        set { defaults.set(newValue.rawValue, forKey: "mode") }
    }
    private var item: NSStatusItem?
    private var activity = Activity.disabled {
        didSet {
            item?.button?.toolTip = activity.title
            item?.button?.setAccessibilityLabel("CapsLockNoDelay: \(activity.title)")
        }
    }
    private var monitor: KeyboardMonitor?
    private var timer: Timer?
    private var lastRoute: Route?
    private var nextNativeCheck = Date.distantPast
    private var sleeping = false
    private var generation = 0
    private let queue = DispatchQueue(label: "CapsLockNoDelay.native")
    private var native = NativeDelay()

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let id = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: id)
            .contains(where: { $0.processIdentifier != getpid() }) {
            explain("CapsLockNoDelay is already running.", "Quit the other copy before opening this one.")
            NSApp.terminate(nil)
            return
        }
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item?.button?.title = "⇪"
        let menu = NSMenu()
        menu.delegate = self
        item?.menu = menu
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(sleep), name: NSWorkspace.willSleepNotification, object: nil)
        center.addObserver(self, selector: #selector(wake), name: NSWorkspace.didWakeNotification, object: nil)
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            self?.recheck()
        }
        retry()
    }

    private func stop() {
        generation += 1
        monitor?.stop()
        monitor = nil
    }

    @objc private func sleep() {
        sleeping = true
        stop()
    }

    @objc private func wake() {
        sleeping = false
        retry()
    }

    func applicationWillTerminate(_ notification: Notification) {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        timer?.invalidate()
        stop()
        if !queue.sync(execute: { native.restore() }) {
            explain("Could not confirm the delay reset.", "Check CapsLockDelayOverride or restart your Mac.")
        }
        if let item = item { NSStatusBar.system.removeStatusItem(item) }
    }

    private var requested: Route {
        guard enabled else { return .disabled }
        return route(enabled: true, mode: mode, roman: .current,
                     pair: mode == .language && InputSourceManager.hasPair)
    }

    private func recheck() {
        guard !sleeping, enabled else { return }
        if requested != lastRoute || (activity == .native && Date() >= nextNativeCheck) {
            retry()
        } else if activity == .permission && CGPreflightListenEventAccess() {
            retry()
        } else if let monitor = monitor {
            if CGPreflightListenEventAccess() {
                activity = monitor.hasKeyboard ? (mode == .language ? .language : .compatibility) : .waiting
                monitor.refresh()
            }
            else { stop(); activity = .permission }
        }
    }

    @objc private func retry() {
        guard !sleeping else { return }
        stop()
        let ticket = generation
        let target = requested
        lastRoute = target
        activity = .checking
        queue.async { [self] in
            let result: NativeDelay.Status
            if target == .native {
                result = native.enable()
            } else {
                result = native.restore() ? .fallback : .uncertain
            }
            DispatchQueue.main.async { [self] in
                guard generation == ticket else { return }
                guard requested == target else { return retry() }
                switch result {
                case .uncertain: activity = .failed("Check native delay and Retry")
                case .active:
                    activity = .native
                    nextNativeCheck = Date(timeIntervalSinceNow: 60)
                case .fallback: configure(target)
                }
            }
        }
    }

    private func configure(_ target: Route) {
        switch target {
        case .disabled: activity = .disabled
        case .system: activity = .failed("macOS switches input sources")
        case .unknown: activity = .failed("Check input source settings")
        case .missingPair: activity = .failed("Add Thai and English input sources")
        case .language, .native, .lock:
            let language = target == .language
            let session = TapSession(lock: language ? nil : CapsLockManager())
            var reason = "Cannot monitor keyboard. Choose Retry."
            let status = monitorStatus(allowed: CGPreflightListenEventAccess()) {
                if let error = session.reset() { reason = error; return false }
                let listener = KeyboardMonitor(session: session, valid: { [weak self] in
                    guard let self = self else { return false }
                    guard self.requested == target, CGPreflightListenEventAccess() else {
                        self.retry()
                        return false
                    }
                    return true
                }, failure: { [weak self] error in
                    self?.stop()
                    self?.activity = .failed(error)
                })
                guard listener.start() else { return false }
                monitor = listener
                return true
            }
            switch status {
            case .permission: activity = .permission
            case .failed: activity = .failed(reason)
            case .active: activity = monitor?.hasKeyboard == true ? (language ? .language : .compatibility) : .waiting
            }
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ title: String, _ action: Selector? = nil, checked: Bool = false, key: String = "") {
            let entry = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
            entry.target = self
            entry.state = checked ? .on : .off
        }
        add(activity.title)
        add(enabled ? "Disable" : "Enable", #selector(toggle))
        menu.addItem(.separator())
        for choice in Mode.allCases {
            add(choice.rawValue, #selector(selectMode(_:)), checked: mode == choice)
            menu.items.last?.representedObject = choice
        }
        menu.addItem(.separator())
        if activity == .permission { add("Allow Input Monitoring…", #selector(permission)) }
        if enabled || activity != .disabled { add("Retry", #selector(retry), key: "r") }
        add("Diagnostics…", #selector(diagnostics))
        if #available(macOS 13, *) {
            let state = SMAppService.mainApp.status
            add(state == .requiresApproval ? "Approve in Login Items…" : "Launch at Login",
                #selector(login), checked: state == .enabled)
        } else {
            add("Launch at Login: use Users & Groups")
        }
        menu.addItem(.separator())
        add("Quit CapsLockNoDelay", #selector(quit), key: "q")
    }

    @objc private func toggle() {
        enabled.toggle()
        retry()
    }

    @objc private func selectMode(_ sender: NSMenuItem) {
        guard let choice = sender.representedObject as? Mode else { return }
        mode = choice
        retry()
    }

    @objc private func permission() {
        guard activity == .permission, requested == lastRoute, enabled else { return }
        if CGPreflightListenEventAccess() || CGRequestListenEventAccess() { return retry() }
        let path = "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"
        let opened = URL(string: path).map { NSWorkspace.shared.open($0) } ?? false
        if let hint = settingsHint(opened: opened) { explain("Could not open Settings.", hint) }
    }

    @objc private func login() {
        guard #available(macOS 13, *) else { return }
        let service = SMAppService.mainApp
        do {
            switch service.status {
            case .enabled: try service.unregister()
            case .requiresApproval: SMAppService.openSystemSettingsLoginItems()
            default: try service.register()
            }
        } catch {
            explain("Could not change Launch at Login.", "Check System Settings → General → Login Items.")
        }
    }

    @objc private func diagnostics() {
        var info = "\(mode.rawValue)\n\(activity.title)\nSystem language switch: \(RomanSwitch.current)"
        switch lastRoute {
        case .system, .unknown, .missingPair, .language:
            info += "\nCheck Keyboard → Input Sources. For Language mode, add Thai and English and turn off macOS Caps Lock switching."
        default: break
        }
        if activity == .native { info += "\nIf short taps still fail, choose Compatibility." }
        if activity == .permission { info += "\nPrivacy & Security → Input Monitoring. Allow the app, then Retry." }
        explain("CapsLockNoDelay", info)
    }

    private func explain(_ title: String, _ detail: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        alert.runModal()
    }

    @objc private func quit() { NSApp.terminate(nil) }
}
