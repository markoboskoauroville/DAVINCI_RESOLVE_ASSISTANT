// Login.swift: one LaunchAgent (v46; from STAR_SWIFT app/Login.swift). launchd runs the keeper of the Mackie port (Mackie.swift) at login
// and starts it again if it dies; the keeper opens the app once in each login, out of sight (--login).
// The app writes and loads the agent when it is missing. A switch-off with `launchctl disable` (Swift Matrix, Clean Start) stays.
import AppKit
import Security

enum Login {
    static let LABEL = "com.mantra.resolve-assistant"
    static var plist: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents/\(LABEL).plist")
    }
    static func applyAtStart() {
        let app = Bundle.main.bundlePath
        guard app.hasPrefix("/Applications/"), let exe = Bundle.main.executablePath else { return }      // a build copy never registers itself
        DispatchQueue.global(qos: .utility).async {
            let d: NSDictionary = ["Label": LABEL, "ProgramArguments": [exe, "--mackie-port"], "RunAtLoad": true, "KeepAlive": true,
                                   "ProcessType": "Interactive", "AssociatedBundleIdentifiers": Bundle.main.bundleIdentifier ?? ""]
            if NSDictionary(contentsOf: plist) != d {
                do {
                    try FileManager.default.createDirectory(at: plist.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try PropertyListSerialization.data(fromPropertyList: d, format: .xml, options: 0).write(to: plist, options: .atomic)
                } catch { log("login start NOT written: \(error)"); return }
            }
            let domain = "gui/\(getuid())"                  // a loaded keeper is never touched: Resolve would lose the port
            if launchctl(["print", "\(domain)/\(LABEL)"]) != 0 { log("\(LABEL) loaded: \(launchctl(["bootstrap", domain, plist.path]))") }
        }
    }
    /// in the keeper: a new login = the app opened; a keeper started again in the same login leaves his OFF alone
    static func openAppOnce() {
        var id = SecuritySessionId(), bits = SessionAttributeBits()
        guard SessionGetInfo(callerSecuritySession, &id, &bits) == errSecSuccess, UserDefaults.standard.integer(forKey: "loginSession") != Int(id) else { return }
        UserDefaults.standard.set(Int(id), forKey: "loginSession")
        guard let bundle = Bundle.main.bundleIdentifier, NSRunningApplication.runningApplications(withBundleIdentifier: bundle).isEmpty else { return }
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/open"); p.arguments = ["-g", "-a", Bundle.main.bundlePath, "--args", "--login"]
        try? p.run()
    }
    static func launchctl(_ args: [String]) -> Int32 {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/launchctl"); p.arguments = args
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return -1 }
        p.waitUntilExit(); return p.terminationStatus
    }
}
