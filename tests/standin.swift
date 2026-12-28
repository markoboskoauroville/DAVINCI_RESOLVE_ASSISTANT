// standin.swift: the hand of tests/multicam_behind.sh.
//   standin press <n>     G(n) as G815 Lights receives it; samples the active app every ms: "away <ms> back <yes|no> app <name>"
//   standin window <s>    a small text window on the built-in display holds the front for <s> seconds; commands on stdin,
//                         one a line: "front", "press <n>", "quit"
//   standin idle          seconds since the last key, click or move
//   standin key <L|K>     a transport key to Resolve, which must be the active app
import AppKit

typealias FrontFn = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>) -> Int32
typealias PidFn = @convention(c) (UnsafePointer<ProcessSerialNumber>, UnsafeMutablePointer<pid_t>) -> OSStatus
let sky = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW)
let his = dlopen("/System/Library/Frameworks/ApplicationServices.framework/Frameworks/HIServices.framework/HIServices", RTLD_NOW)
let frontFn = unsafeBitCast(dlsym(sky, "_SLPSGetFrontProcess")!, to: FrontFn.self), pidFn = unsafeBitCast(dlsym(his, "GetProcessPID")!, to: PidFn.self)
func frontPid() -> pid_t { var p = ProcessSerialNumber(); _ = frontFn(&p); var o: pid_t = 0; _ = pidFn(&p, &o); return o }
func ms() -> Double { Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1e6 }
func say(_ s: String) { print(s); fflush(stdout) }

/// the first window on top, menus and panels left out
func topPid() -> pid_t { ((CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], 0) as? [[String: Any]])?.first { ($0[kCGWindowLayer as String] as? Int) == 0 }?[kCGWindowOwnerPID as String] as? pid_t) ?? 0 }
func name(_ p: pid_t) -> String { NSRunningApplication(processIdentifier: p)?.bundleIdentifier ?? "standin" }

/// for 2 s after the press: when another app became active, and which app is active and on top at the end
func press(_ n: Int) -> String {
    let me = frontPid(), t0 = ms()
    DistributedNotificationCenter.default().postNotificationName(.init("community.auroville.g815lights.gkey"), object: nil, userInfo: ["key": n], deliverImmediately: true)
    var last = me, first = -1.0, changes = 0, note = ""
    while ms() - t0 < 2000 {
        let p = frontPid()
        if p != last { changes += 1; if first < 0 { first = ms() - t0 } else { note += String(format: " (%@ at %.0f ms, last click %.1f s and key %.1f s before)", name(p), ms() - t0, CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .leftMouseDown), CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)) }; last = p }
        usleep(1000)
    }
    return String(format: "from %@ front_after %.0f changes %d then %@ top %@", name(me), first, changes, name(last), name(topPid())) + note
}

let a = CommandLine.arguments
switch a.count > 1 ? a[1] : "" {
case "idle": say(String(Int(CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!))))
case "press": say(press(Int(a[2])!))
case "key":
    guard let r = NSRunningApplication.runningApplications(withBundleIdentifier: "com.blackmagic-design.DaVinciResolve").first else { exit(1) }
    for down in [true, false] {
        let e = CGEvent(keyboardEventSource: nil, virtualKey: a[2] == "L" ? 37 : 40, keyDown: down)!; e.flags = []
        e.postToPid(r.processIdentifier); usleep(30000)
    }
case "window":
    let app = NSApplication.shared; app.setActivationPolicy(.regular)
    let was = NSWorkspace.shared.frontmostApplication
    let scr = NSScreen.screens.first { CGDisplayIsBuiltin($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as! CGDirectDisplayID) != 0 }
    guard let f = scr?.visibleFrame else { say("no built-in display"); exit(3) }
    let w = NSWindow(contentRect: NSRect(x: f.midX - 240, y: f.midY - 60, width: 480, height: 120), styleMask: [.titled], backing: .buffered, defer: false)
    w.title = "Multicam test (closes by itself)"
    let tv = NSTextView(frame: w.contentView!.bounds); tv.font = .systemFont(ofSize: 18); w.contentView!.addSubview(tv)
    tv.isAutomaticTextReplacementEnabled = false; tv.isAutomaticSpellingCorrectionEnabled = false; tv.isAutomaticTextCompletionEnabled = false
    func end() { was?.activate(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { exit(0) } }
    DispatchQueue.main.async { w.makeKeyAndOrderFront(nil); app.activate(ignoringOtherApps: true); w.makeFirstResponder(tv) }
    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { say(frontPid() == getpid() ? "ready" : "not in front") }
    DispatchQueue.main.asyncAfter(deadline: .now() + Double(a[2])!) { say("time is up"); end() }
    Thread {
        while let line = readLine() {
            let p = line.split(separator: " ", maxSplits: 2).map(String.init)
            if p[0] == "quit" { DispatchQueue.main.async { end() }; return }
            if p[0] == "front" { DispatchQueue.main.sync { app.activate(ignoringOtherApps: true); w.makeKeyAndOrderFront(nil) }; Thread.sleep(forTimeInterval: 0.5); say(frontPid() == getpid() ? "ready" : "not in front") }
            if p[0] == "press" { say(press(Int(p[1])!)) }
        }
    }.start()
    app.run()
default: exit(2)
}
