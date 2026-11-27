import AppKit

let home = FileManager.default.homeDirectoryForCurrentUser
let configURL = home.appendingPathComponent(".wakeful.json")

// Command-line tools (not .app bundles) we can watch, keyed by executable name.
let cliTools = ["claude": "Claude Code"]
let thermalNames = [0: "Normal", 1: "Warm", 2: "Hot", 3: "Critical"]
let thermalSerious = 2, thermalCritical = 3
let showMenuNotification = Notification.Name("com.wakeful.app.showMenu")

// MARK: - Small helpers

/// Run a program and return its exit status and output.
@discardableResult
func run(_ path: String, _ args: [String]) -> (status: Int32, out: String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { return (-1, "") }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return (p.terminationStatus, String(decoding: data, as: UTF8.self))
}

