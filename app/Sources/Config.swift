import Foundation

// MARK: - Settings (~/.wakeful.json, shared with the Python version)

struct Config {
    var raw: [String: Any] = [:]  // keeps any keys we don't know about

    var apps: [String] {
        get { raw["apps"] as? [String] ?? ["Claude", "Claude Code"] }
        set { raw["apps"] = newValue }
    }
    var enabled: Bool {
        get { (raw["enabled"] as? NSNumber)?.boolValue ?? true }
        set { raw["enabled"] = newValue }
    }
    var minBattery: Int {
        get { (raw["min_battery"] as? NSNumber)?.intValue ?? 20 }
        set { raw["min_battery"] = newValue }
    }
    // Seconds between regular checks. App launches/quits and heat changes are noticed instantly anyway.
    var interval: Double { (raw["interval"] as? NSNumber)?.doubleValue ?? 60 }
    // How long "Hot" may last before we let the Mac sleep.
    var hotSeconds: Double { (raw["hot_seconds"] as? NSNumber)?.doubleValue ?? 120 }

    static func load() -> Config {
        guard let data = try? Data(contentsOf: configURL),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return Config() }
        return Config(raw: obj)
    }

    func save() {
        var out = raw
        out["apps"] = apps; out["enabled"] = enabled; out["min_battery"] = minBattery
        if let data = try? JSONSerialization.data(withJSONObject: out, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: configURL)
        }
    }
}

