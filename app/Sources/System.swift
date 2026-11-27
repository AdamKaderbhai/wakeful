import AppKit
import IOKit
import IOKit.ps

// MARK: - System checks

/// Names of running .app bundles (e.g. "Claude"), plus known command-line tools ("Claude Code").
/// Helper processes nested inside an app count as the app itself.
func runningApps() -> Set<String> {
    var names = Set<String>()
    for line in run("/bin/ps", ["-axo", "comm="]).out.split(separator: "\n") {
        let parts = line.trimmingCharacters(in: .whitespaces).split(separator: "/").map(String.init)
        if let app = parts.first(where: { $0.hasSuffix(".app") }) {
            names.insert(String(app.dropLast(4)))
        } else if let last = parts.last, let tool = cliTools[last] {
            names.insert(tool)
        }
    }
    return names
}

/// Real apps you could choose to watch (the ones with a Dock icon), not background helpers.
func pickableApps() -> Set<String> {
    Set(NSWorkspace.shared.runningApplications
        .filter { $0.activationPolicy == .regular }
        .compactMap { $0.bundleURL?.deletingPathExtension().lastPathComponent })
}

/// (percent, onAC). percent is nil on Macs without a battery.
func batteryStatus() -> (Int?, Bool) {
    guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return (nil, true) }
    let source = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String?
    let onAC = source == kIOPSACPowerValue
    let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] ?? []
    for ps in list {
        if let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
           let cap = d[kIOPSCurrentCapacityKey] as? Int,
           let max = d[kIOPSMaxCapacityKey] as? Int, max > 0 {
            return (cap * 100 / max, onAC)
        }
    }
    return (nil, onAC)
}

func lidClosed() -> Bool {
    let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
    guard service != 0 else { return false }
    defer { IOObjectRelease(service) }
    let value = IORegistryEntryCreateCFProperty(service, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)
    return (value?.takeRetainedValue() as? Bool) ?? false
}

func sleepDisabledNow() -> Bool {
    run("/usr/bin/pmset", ["-g"]).out
        .split(separator: "\n")
        .first { $0.contains("SleepDisabled") }?
        .trimmingCharacters(in: .whitespaces).hasSuffix("1") ?? false
}

/// Flip lid-closed sleep. Needs the narrow sudoers rule from the README;
/// `sudo -n` fails right away instead of waiting for a password.
func setSleepDisabled(_ flag: Bool) -> Bool {
    run("/usr/bin/sudo", ["-n", "/usr/bin/pmset", "-a", "disablesleep", flag ? "1" : "0"]).status == 0
}

/// The Wi-Fi interface name, usually "en0".
func wifiDevice() -> String? {
    let lines = run("/usr/sbin/networksetup", ["-listallhardwareports"]).out.split(separator: "\n")
    guard let i = lines.firstIndex(where: { $0.contains("Hardware Port: Wi-Fi") }), i + 1 < lines.count
    else { return nil }
    return lines[i + 1].replacingOccurrences(of: "Device:", with: "").trimmingCharacters(in: .whitespaces)
}

/// Turn Wi-Fi off and on so macOS rejoins a saved network. Returns a line for the log.
func restartWiFi() -> String {
    let ns = "/usr/sbin/networksetup"
    guard let dev = wifiDevice() else { return "No Wi-Fi hardware found" }
    // If you turned Wi-Fi off on purpose, leave it off.
    guard run(ns, ["-getairportpower", dev]).out.contains(": On") else { return "Wi-Fi is turned off; leaving it" }
    run(ns, ["-setairportpower", dev, "off"])
    Thread.sleep(forTimeInterval: 3)
    let ok = run(ns, ["-setairportpower", dev, "on"]).status == 0
    return ok ? "Restarted Wi-Fi" : "Couldn't turn Wi-Fi back on"
}

func minutes(_ seconds: TimeInterval) -> String {
    let m = Int(seconds / 60)
    return m < 1 ? "under a minute" : "\(m) min"
}

func log(_ line: String) {
    print("\(Date()) \(line)")
    fflush(stdout)
}

func sleepNow() {
    if run("/usr/bin/pmset", ["sleepnow"]).status != 0 {
        run("/usr/bin/sudo", ["-n", "/usr/bin/pmset", "sleepnow"])
    }
}

/// Restore sleep even if we die without cleaning up (crash, kill -9, force quit).
/// A tiny shell in its own session waits for our PID to disappear, then turns sleep back on.
/// Harmless if we already restored it.
func startGuardian() {
    let script = "while kill -0 \(getpid()) 2>/dev/null; do sleep 2; done; " +
                 "/usr/bin/sudo -n /usr/bin/pmset -a disablesleep 0"
    var attr: posix_spawnattr_t?
    posix_spawnattr_init(&attr)
    posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETSID))  // survives our process group being killed
    var actions: posix_spawn_file_actions_t?
    posix_spawn_file_actions_init(&actions)
    for fd: Int32 in 0...2 {
        posix_spawn_file_actions_addopen(&actions, fd, "/dev/null", fd == 0 ? O_RDONLY : O_WRONLY, 0)
    }
    var argv: [UnsafeMutablePointer<CChar>?] = ["/bin/sh", "-c", script].map { (s: String) in strdup(s) } + [nil]
    var pid: pid_t = 0
    posix_spawn(&pid, "/bin/sh", &actions, &attr, &argv, environ)
    argv.forEach { free($0) }
    posix_spawn_file_actions_destroy(&actions)
    posix_spawnattr_destroy(&attr)
}

