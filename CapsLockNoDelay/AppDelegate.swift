import Cocoa
import Carbon

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let sources = InputSourceManager()
    private var item: NSStatusItem?
    private var monitor: KeyboardMonitor?
    private var timer: Timer?
    private var activity = Activity.waiting {
        didSet {
            guard activity != oldValue || item?.button?.toolTip == nil else { return }
            item?.button?.toolTip = activity.title
            item?.button?.setAccessibilityLabel("CapsLockNoDelay: \(activity.title)")
        }
    }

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
        center.addObserver(self, selector: #selector(sleep(_:)), name: NSWorkspace.willSleepNotification, object: nil)
        center.addObserver(self, selector: #selector(wake(_:)), name: NSWorkspace.didWakeNotification, object: nil)
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(refreshSources(_:)),
            name: Notification.Name(kTISNotifyEnabledKeyboardInputSourcesChanged as String), object: nil)
        configure()
    }

    private func stop() {
        monitor?.stop()
        monitor = nil
        timer?.invalidate()
        timer = nil
    }

    @objc private func sleep(_ notification: Notification) {
        stop()
    }

    @objc private func wake(_ notification: Notification) {
        configure()
    }

    func applicationWillTerminate(_ notification: Notification) {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        DistributedNotificationCenter.default().removeObserver(self)
        stop()
        if let item = item { NSStatusBar.system.removeStatusItem(item) }
    }

    private func configure() {
        stop()
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            self?.recheck()
        }
        refreshSources()
    }

    @objc private func refreshSources(_ notification: Notification? = nil) {
        guard timer != nil else { return }
        sources.refresh()
        recheck()
    }

    private var blocked: Activity? {
        blocker(roman: .current, pair: sources.hasPair, allowed: CGPreflightListenEventAccess())
    }

    private func pause(_ reason: Activity) {
        monitor?.stop()
        monitor = nil
        activity = reason
    }

    private func recheck() {
        guard timer != nil else { return }
        if let reason = blocked { return pause(reason) }
        if monitor == nil {
            let listener = KeyboardMonitor(onPress: { [weak self] in self?.press() },
                                           changed: { [weak self] in self?.recheck() },
                                           failure: { [weak self] in self?.pause(.unavailable) })
            guard listener.start() else { activity = .unavailable; return }
            monitor = listener
        }
        guard monitor?.hasKeyboard == true else { activity = .waiting; return }
        guard activity != .selectionFailed else { return }
        activity = sources.supportsCurrent ? .ready : .unsupported
    }

    private func press() {
        if let reason = blocked { return pause(reason) }
        let result = sources.switchLanguage()
        if result != activity { activity = result }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        recheck()
        menu.removeAllItems()
        func add(_ title: String, _ action: Selector? = nil, key: String = "") {
            let entry = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
            entry.target = self
        }
        add(activity.title, activity == .permission ? #selector(permission) : nil)
        menu.addItem(.separator())
        add("Quit CapsLockNoDelay", #selector(quit), key: "q")
    }

    @objc private func permission() {
        guard timer != nil, blocked == .permission else { return recheck() }
        if CGRequestListenEventAccess() { return recheck() }
        let path = "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"
        let opened = URL(string: path).map { NSWorkspace.shared.open($0) } ?? false
        if let hint = settingsHint(opened: opened) { explain("Could not open Settings.", hint) }
    }

    private func explain(_ title: String, _ detail: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        alert.runModal()
    }

    @objc private func quit() { NSApp.terminate(nil) }
}
