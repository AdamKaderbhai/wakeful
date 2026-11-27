import Foundation

// MARK: - Start at login (a launchd agent that also restarts us after a crash)

enum LoginItem {
    static let label = "com.wakeful.app"
    static let plistURL = home.appendingPathComponent("Library/LaunchAgents/\(label).plist")
    static let domain = "gui/\(getuid())"
    static var exe: String { Bundle.main.executablePath ?? CommandLine.arguments[0] }

    static func programInPlist() -> String? {
        guard let dict = NSDictionary(contentsOf: plistURL),
              let args = dict["ProgramArguments"] as? [String] else { return nil }
        return args.first
    }

    static var isEnabled: Bool { programInPlist() == exe }

    /// PID of the running launchd job, if any.
    static func jobPID() -> pid_t? {
        let out = run("/bin/launchctl", ["print", "\(domain)/\(label)"]).out
        for line in out.split(separator: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("pid = "), let pid = Int32(t.dropFirst(6)) { return pid }
        }
        return nil
    }

    /// Write the agent. Returns true if launchd is now starting a fresh copy and this one should quit.
    static func enable() -> Bool {
        let log = home.appendingPathComponent("Library/Logs/wakeful.log").path
        let plist: [String: Any] = [
            "Label": label,
            "ProgramArguments": [exe],
            "RunAtLoad": true,                              // start at login
            "KeepAlive": ["SuccessfulExit": false],         // restart only after a crash
            "ThrottleInterval": 10,                         // never restart more than every 10s
            "LimitLoadToSessionType": "Aqua",
            "StandardOutPath": log,
            "StandardErrorPath": log,
        ]
        try? FileManager.default.createDirectory(at: plistURL.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        guard let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0),
              (try? data.write(to: plistURL)) != nil else { return false }

        if jobPID() == getpid() { return false }  // we already are the launchd copy
        // Hand over: (re)load the agent so launchd owns Wakeful and can restart it after crashes.
        run("/bin/launchctl", ["bootout", "\(domain)/\(label)"])
        return run("/bin/launchctl", ["bootstrap", domain, plistURL.path]).status == 0
    }

    /// Stop starting at login. Doesn't stop the running app.
    static func disable() {
        try? FileManager.default.removeItem(at: plistURL)
    }
}

