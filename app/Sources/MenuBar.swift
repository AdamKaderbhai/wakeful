import AppKit

// MARK: - Menu bar UI

/// A menu item that runs a closure when chosen.
final class ActionItem: NSMenuItem {
    private let handler: () -> Void
    init(_ title: String, key: String = "", state: Bool = false, _ handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: key)
        target = self
        self.state = state ? .on : .off
    }
    required init(coder: NSCoder) { fatalError("not used") }
    @objc private func fire() { handler() }
}

func infoItem(_ title: String) -> NSMenuItem {
    let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
    item.isEnabled = false
    return item
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let monitor = Monitor()
    private var statusItem: NSStatusItem!
    private var status: Status?
    private var cfg = Config.load()
    private var signalSources: [DispatchSourceSignal] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        startGuardian()

        // Quit cleanly (restoring sleep) on kill, Ctrl+C or a closed terminal.
        for sig in [SIGTERM, SIGINT, SIGHUP] {
            signal(sig, SIG_IGN)
            let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            src.setEventHandler { NSApp.terminate(nil) }
            src.resume()
            signalSources.append(src)
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        statusItem.menu = menu
        setIcon("sun.max", "Wakeful is starting")

        monitor.onUpdate = { [weak self] status, cfg in
            self?.status = status
            self?.cfg = cfg
            self?.refreshIcon()
        }

        // Re-check right away when apps open or quit, or the heat level changes.
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            ws.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in self?.monitor.checkNow() }
        }
        ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: nil) { [weak self] _ in
            self?.monitor.didWake()
        }
        NotificationCenter.default.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification,
                                               object: nil, queue: nil) { [weak self] _ in self?.monitor.checkNow() }

        // Opening the app while it's already running pops the menu up at the mouse,
        // so it's reachable even if the menu bar icon is hidden behind the notch.
        DistributedNotificationCenter.default().addObserver(
            forName: showMenuNotification, object: nil, queue: .main) { [weak self] _ in self?.showMenuAtMouse() }

        // Upgrading from the Python version: point "start at login" at this app instead.
        if Bundle.main.bundlePath.hasPrefix("/Applications/"),
           let old = LoginItem.programInPlist(), old.contains("python"), LoginItem.enable() {
            NSApp.terminate(nil)
            return
        }

        monitor.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        monitor.shutdown()
    }

    /// Pick any app from disk, whether or not it's running.
    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.title = "Choose an app to watch"
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let name = url.deletingPathExtension().lastPathComponent
        monitor.update { if !$0.apps.contains(name) { $0.apps.append(name) } }
    }

    private func showMenuAtMouse() {
        guard let menu = statusItem.menu else { return }
        NSApp.activate(ignoringOtherApps: true)
        menuNeedsUpdate(menu)
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    private func setIcon(_ symbol: String, _ tooltip: String) {
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: tooltip)
        image?.isTemplate = true  // adapts to light/dark menu bar
        statusItem.button?.image = image
        statusItem.button?.toolTip = tooltip
    }

    private func refreshIcon() {
        guard let s = status else { return }
        if s.error != nil { setIcon("exclamationmark.triangle", "Wakeful: \(s.error!)") }
        else if s.thermal >= thermalSerious { setIcon("thermometer.sun.fill", "Wakeful: \(s.reason)") }
        else if !cfg.enabled { setIcon("pause.circle", "Wakeful: Paused") }
        else if s.awake { setIcon("sun.max.fill", "Wakeful: \(s.reason)") }
        else { setIcon("moon.zzz", "Wakeful: \(s.reason)") }
    }

    // Rebuilt every time the menu opens, so it's always current.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        if let s = status {
            menu.addItem(infoItem(s.awake ? "☀︎  Awake — lid can be closed" : "☾  Normal sleep"))
            menu.addItem(infoItem(s.reason))
            var parts: [String] = []
            if let b = s.battery { parts.append("Battery \(b)%" + (s.onAC ? " · plugged in" : "")) }
            parts.append("Heat: \(thermalNames[s.thermal] ?? "?")")
            menu.addItem(infoItem(parts.joined(separator: " · ")))
            menu.addItem(infoItem(s.internet))
            if let e = s.error { menu.addItem(infoItem("⚠︎  " + e)) }
        } else {
            menu.addItem(infoItem("Checking…"))
        }

        menu.addItem(.separator())
        menu.addItem(infoItem("Keep awake while these run:"))
        for app in cfg.apps {
            let running = status?.running.contains(app) ?? false
            let item = NSMenuItem(title: "\(running ? "●" : "○")  \(app)", action: nil, keyEquivalent: "")
            let sub = NSMenu()
            sub.addItem(infoItem(running ? "Running now" : "Not running"))
            sub.addItem(ActionItem("Stop watching \(app)") { [weak self] in
                self?.monitor.update { $0.apps.removeAll { $0 == app } }
            })
            item.submenu = sub
            menu.addItem(item)
        }

        // Suggested: Claude apps (even when not running) + other open apps.
        // Never offered: apps that are always running, which would keep the Mac awake forever.
        let alwaysOn: Set<String> = ["Finder", "Wakeful", "System Settings"]
        let sortByName = { (a: String, b: String) in a.localizedCaseInsensitiveCompare(b) == .orderedAscending }
        let suggested = ["Claude", "Claude Code"].filter { !cfg.apps.contains($0) }
        let others = pickableApps().subtracting(alwaysOn).subtracting(cfg.apps).subtracting(suggested)
            .sorted(by: sortByName)
        let add = NSMenuItem(title: "Add App", action: nil, keyEquivalent: "")
        let addMenu = NSMenu()
        let addAction = { (name: String) in ActionItem(name) { [weak self] in self?.monitor.update { $0.apps.append(name) } } }
        suggested.forEach { addMenu.addItem(addAction($0)) }
        if !others.isEmpty {
            if !suggested.isEmpty { addMenu.addItem(.separator()) }
            addMenu.addItem(infoItem("Open now"))
            others.forEach { addMenu.addItem(addAction($0)) }
        }
        addMenu.addItem(.separator())
        addMenu.addItem(ActionItem("Choose Other App…") { [weak self] in self?.chooseApp() })
        add.submenu = addMenu
        menu.addItem(add)

        menu.addItem(.separator())
        menu.addItem(ActionItem(cfg.enabled ? "Pause Wakeful" : "Resume Wakeful") { [weak self] in
            self?.monitor.update { $0.enabled.toggle() }
        })

        let guardItem = NSMenuItem(title: "Sleep below \(cfg.minBattery)% battery", action: nil, keyEquivalent: "")
        let guardMenu = NSMenu()
        for level in [10, 15, 20, 25, 30, 40, 50] {
            guardMenu.addItem(ActionItem("\(level)%", state: level == cfg.minBattery) { [weak self] in
                self?.monitor.update { $0.minBattery = level }
            })
        }
        guardItem.submenu = guardMenu
        menu.addItem(guardItem)

        menu.addItem(ActionItem("Start at Login", state: LoginItem.isEnabled) {
            if LoginItem.isEnabled { LoginItem.disable() }
            else if LoginItem.enable() { NSApp.terminate(nil) }  // launchd starts the new copy
        })

        menu.addItem(.separator())
        menu.addItem(ActionItem("Quit Wakeful", key: "q") { NSApp.terminate(nil) })
    }
}

