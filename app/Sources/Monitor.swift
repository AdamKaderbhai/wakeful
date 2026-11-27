import Foundation
import Network

// MARK: - Monitor (all state lives on one serial queue, so checks and shutdown never race)

struct Status {
    var awake: Bool
    var reason: String
    var battery: Int?
    var onAC: Bool
    var thermal: Int
    var error: String?
    var running: Set<String>
    var internet: String
}

final class Monitor {
    private let queue = DispatchQueue(label: "wakeful.monitor")
    private var cfg = Config.load()
    private var blocking = false
    private var stopped = false
    private var hotSince: Date?
    private var timer: DispatchSourceTimer?
    private var lastLogLine = ""

    // Internet watch
    private let pathMonitor = NWPathMonitor()
    private let session = URLSession(configuration: .ephemeral)
    private var internetCheck: DispatchWorkItem?
    private var online: Bool?               // nil = not checked yet
    private var offlineSince: Date?
    private var lastWiFiRestart: Date?
    private var restartedThisOutage = false

    /// Called on the main thread after every check.
    var onUpdate: ((Status, Config) -> Void)?

    func start() {
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: cfg.interval)
        t.setEventHandler { [weak self] in self?.check() }
        timer = t
        t.resume()

        // macOS tells us instantly when Wi-Fi drops or changes; confirm with a real check soon after.
        pathMonitor.pathUpdateHandler = { [weak self] _ in self?.scheduleInternetCheck(after: 5) }
        pathMonitor.start(queue: queue)
        queue.async { self.scheduleInternetCheck(after: 3) }
    }

    func checkNow() { queue.async { self.check() } }

    /// After the Mac wakes from sleep, the time asleep shouldn't count as "offline".
    func didWake() {
        queue.async {
            self.online = nil
            self.offlineSince = nil
            self.lastWiFiRestart = nil
            self.restartedThisOutage = false
            self.scheduleInternetCheck(after: 15)
        }
    }

    // MARK: Internet

    /// Runs on `queue`. Replaces any check already scheduled.
    private func scheduleInternetCheck(after seconds: Double) {
        guard !stopped else { return }
        internetCheck?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.checkInternet() }
        internetCheck = item
        queue.asyncAfter(deadline: .now() + seconds, execute: item)
    }

    /// "Online" means we can reach Claude over HTTPS. Any HTTP reply counts; a hotel login
    /// page can't fake HTTPS, so it correctly counts as offline.
    private func checkInternet() {
        // "internet_check_url" in the config overrides the address (used for testing).
        let address = cfg.raw["internet_check_url"] as? String ?? "https://claude.ai"
        var req = URLRequest(url: URL(string: address) ?? URL(string: "https://claude.ai")!,
                             cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 15)
        req.httpMethod = "HEAD"
        session.dataTask(with: req) { [weak self] _, response, _ in
            self?.queue.async { self?.handleInternet(reachable: response != nil) }
        }.resume()
    }

    private func handleInternet(reachable: Bool) {
        guard !stopped else { return }
        let now = Date()
        if reachable {
            if online == false, let since = offlineSince {
                log("Internet back after \(minutes(now.timeIntervalSince(since)))" +
                    (restartedThisOutage ? " (after Wi-Fi restart)" : " (on its own)"))
            }
            online = true
            offlineSince = nil
            restartedThisOutage = false
            scheduleInternetCheck(after: 120)
        } else {
            if online != false { log("Internet offline") }
            online = false
            offlineSince = offlineSince ?? now
            // After a minute offline, turn Wi-Fi off and on; at most once every 5 minutes.
            let longEnough = now.timeIntervalSince(offlineSince!) >= 60
            let restartAllowed = lastWiFiRestart.map { now.timeIntervalSince($0) >= 300 } ?? true
            if cfg.enabled && longEnough && restartAllowed {
                lastWiFiRestart = now
                restartedThisOutage = true
                log(restartWiFi())
            }
            scheduleInternetCheck(after: 30)  // check more often while offline
        }
        check()  // refresh the menu
    }

    private func internetText() -> String {
        switch online {
        case nil: return "Internet: checking…"
        case true?: return "Internet: connected"
        case false?:
            let gone = minutes(Date().timeIntervalSince(offlineSince ?? Date()))
            return "Internet: offline for \(gone)" + (cfg.enabled ? ", reconnecting…" : "")
        }
    }

    func update(_ change: @escaping (inout Config) -> Void) {
        queue.async {
            change(&self.cfg)
            self.cfg.save()
            self.check()
        }
    }

    /// Always give sleep back when quitting.
    func shutdown() {
        queue.sync {
            guard !stopped else { return }
            stopped = true
            timer?.cancel()
            internetCheck?.cancel()
            pathMonitor.cancel()
            if blocking { _ = setSleepDisabled(false); blocking = false }
        }
    }

    private func check() {
        guard !stopped else { return }
        let c = cfg
        let running = runningApps()
        let active = c.apps.filter { running.contains($0) }
        let (percent, onAC) = batteryStatus()
        let batteryOK = onAC || percent == nil || percent! >= c.minBattery

        // Heat: Critical stops right away; Hot only once it has lasted hotSeconds,
        // so a short spike under load doesn't cut off remote access.
        let thermal = ProcessInfo.processInfo.thermalState.rawValue
        let now = Date()
        hotSince = thermal >= thermalSerious ? (hotSince ?? now) : nil
        let tooHot = thermal >= thermalCritical ||
            (thermal >= thermalSerious && now.timeIntervalSince(hotSince!) >= c.hotSeconds)

        let want: Bool, reason: String
        if !c.enabled { (want, reason) = (false, "Paused") }
        else if tooHot { (want, reason) = (false, "Too hot, letting it sleep") }
        else if active.isEmpty { (want, reason) = (false, "None of your apps are running") }
        else if !batteryOK { (want, reason) = (false, "Battery below \(c.minBattery)%, letting it sleep") }
        else { (want, reason) = (true, "Kept awake for " + active.joined(separator: ", ")) }

        // Trust the real setting over memory: a crashed instance's guardian or a manual pmset may have changed it.
        blocking = sleepDisabledNow()
        var error: String?
        var released = false
        if want != blocking {
            if setSleepDisabled(want) {
                released = blocking && !want
                blocking = want
            } else {
                error = "Can't change sleep settings. Is the sudoers rule from the README set up?"
            }
        }

        let status = Status(awake: blocking, reason: reason, battery: percent, onAC: onAC,
                            thermal: thermal, error: error, running: running, internet: internetText())

        // Log only changes (goes to ~/Library/Logs/wakeful.log when started at login).
        let line = "\(blocking ? "awake" : "sleep ok"): \(reason)" + (error.map { " — \($0)" } ?? "")
        if line != lastLogLine {
            lastLogLine = line
            log(line)
        }
        DispatchQueue.main.async { self.onUpdate?(status, c) }

        // We just gave sleep back. With the lid already shut, macOS may not notice
        // until the next lid event, so sleep now.
        if released && lidClosed() { sleepNow() }
    }
}

