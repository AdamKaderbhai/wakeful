// Wakeful: a menu bar app that keeps your Mac awake (even with the lid closed)
// only while apps you choose are running, with battery, heat and internet guards.
//
// Files:
//   main.swift       entry point (single-instance check, starts the app)
//   MenuBar.swift    the menu bar icon and menu
//   Monitor.swift    the rules: decides every minute whether to block sleep; internet watch
//   System.swift     talks to macOS: running apps, battery, lid, heat, pmset, Wi-Fi
//   LoginItem.swift  start at login + restart after a crash (launchd agent)
//   Config.swift     settings in ~/.wakeful.json
//   Shared.swift     constants and the `run` helper
//
// Build: `make build` from the repository root.

import AppKit

// MARK: - Entry point

// Only one Wakeful at a time. If another is just quitting (a handover), give it a moment.
if let id = Bundle.main.bundleIdentifier {
    let others = { NSRunningApplication.runningApplications(withBundleIdentifier: id)
        .filter { $0.processIdentifier != getpid() && !$0.isTerminated } }
    var waited = 0.0
    while !others().isEmpty && waited < 5 { Thread.sleep(forTimeInterval: 0.25); waited += 0.25 }
    if !others().isEmpty {
        // Opened again from Applications/Launchpad: ask the running copy to show its menu.
        DistributedNotificationCenter.default().postNotificationName(
            showMenuNotification, object: nil, userInfo: nil, deliverImmediately: true)
        exit(0)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)  // menu bar only, no Dock icon
app.run()
