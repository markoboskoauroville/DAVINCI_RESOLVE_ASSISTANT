// Mackie.swift: the Mackie (MCU) port over which Resolve takes track and bus faders live (v46, DRA-MP1), and its keeper.
// Resolve lists only the ports that are there before it starts, and does not take a port again that went and came back (measured
// 29.12.2026: 0 of 20 after a restart of the app). So the port does not live in the app: this same binary, started by launchd at
// login with --mackie-port (Login.swift), holds it, without a window, and passes bytes on. The app may quit, start and update.
// Resolve: Preferences > System > Control Panels > Use MIDI audio console, MCU compatible, input and output = MACKIE_NAME.
// Measured: hub briefs/FACTS_MCU.md. Resolve asks "who are you" (F0 7E 00 06 01 F7) once a second; it works without an answer.
// The keeper stays the OLD program after an update, until the next login: keep what passes between the two as it is
// (three-byte MIDI messages, one after the other; an empty message from the app = "tell me every fader").
import CoreMIDI
import Foundation
import AppKit
import QuartzCore

let MACKIE_NAME = "DRA MCU TEST"                            // the name Resolve's setting was measured with
let MACKIE_KEEPER = "community.auroville.resolveassistant.mackie.keeper"
let MACKIE_APP = "community.auroville.resolveassistant.mackie.app"

/// bytes between the app and the keeper, in order (CFMessagePort); what cannot be delivered is dropped
final class MackieLine {
    private let to: String, queue = DispatchQueue(label: "mantra.mackie.line", qos: .userInteractive)
    private var remote: CFMessagePort?
    private let got: ([UInt8]) -> Void
    init(from: String, to: String, got: @escaping ([UInt8]) -> Void) {
        self.to = to; self.got = got
        var c = CFMessagePortContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        let local = CFMessagePortCreateLocal(nil, from as CFString, { _, _, data, info in
            if let info { Unmanaged<MackieLine>.fromOpaque(info).takeUnretainedValue().got([UInt8](data.map { $0 as Data } ?? Data())) }
            return nil
        }, &c, nil)
        if let local { CFMessagePortSetDispatchQueue(local, DispatchQueue(label: "mantra.mackie.in", qos: .userInteractive)) }
        else { log("mackie: \(from) is taken by another process") }
        self.local = local
    }
    private var local: CFMessagePort?
    func send(_ b: [UInt8]) {
        queue.async {
            for _ in 0..<2 {
                if self.remote == nil || !CFMessagePortIsValid(self.remote) { self.remote = CFMessagePortCreateRemote(nil, self.to as CFString) }
                guard let r = self.remote else { return }
                if CFMessagePortSendRequest(r, 0, Data(b) as CFData, 0.05, 0, nil, nil) == kCFMessagePortSuccess { return }
                self.remote = nil                           // the other side was started again: once more, to the new one
            }
        }
    }
}

/// in the app: the faders of Resolve's console
final class MackiePort {
    static let shared = MackiePort()
    private let lock = NSLock()
    private var levels: [Int: Int] = [:]
    private var line: MackieLine?
    /// strip, position: Resolve told it; on the line's own thread
    var onFader: ((Int, Int) -> Void)?
    private var tell: Bool { UserDefaults.standard.bool(forKey: "e16Log") }

    func open() {
        guard line == nil else { return }
        line = MackieLine(from: MACKIE_APP, to: MACKIE_KEEPER) { [weak self] b in
            guard let self else { return }
            for i in stride(from: 0, to: b.count - 2, by: 3) where b[i] & 0xF0 == 0xE0 {
                let s = Int(b[i] & 0xF), v = Int(b[i + 1]) | Int(b[i + 2]) << 7
                self.lock.lock(); self.levels[s] = v; self.lock.unlock()
                if self.tell { log(String(format: "mackie < strip %d %d at %.4f", s + 1, v, CACurrentMediaTime())) }
                self.onFader?(s, v)
            }
        }
        line?.send([])
        // the door for tests: one MIDI message as hex, one notification each ("E1 00 40")
        DistributedNotificationCenter.default().addObserver(forName: Notification.Name("community.auroville.resolveassistant.mackie"),
                                                            object: nil, queue: .main, using: { [weak self] n in
            self?.line?.send((n.userInfo?["bytes"] as? String ?? "").split(separator: " ").compactMap { UInt8($0, radix: 16) })
        })
    }
    /// three-byte messages for Resolve (E16Faders.swift makes them)
    func send(_ b: [UInt8]) {
        if tell { log(String(format: "mackie > %@ at %.4f", b.map { String(format: "%02X", $0) }.joined(separator: " "), CACurrentMediaTime())) }
        line?.send(b)
    }
    /// the keeper tells every fader it knows
    func ask() { line?.send([]) }
    /// the last position (0 ... 16383) Resolve told for each strip (0 ... 7)
    var told: [Int: Int] { lock.lock(); defer { lock.unlock() }; return levels }
    func resolveLeft() { lock.lock(); levels = [:]; lock.unlock() }
}

/// the process launchd keeps: `DaVinciResolveActions --mackie-port`
enum MackieKeeper {
    private static var client = MIDIClientRef(), toResolve = MIDIEndpointRef(), fromResolve = MIDIEndpointRef()
    private static let lock = NSLock()
    private static var told: [UInt8: [UInt8]] = [:]
    private static var line: MackieLine?

    static func run() -> Never {
        line = MackieLine(from: MACKIE_KEEPER, to: MACKIE_APP) { b in
            if b.isEmpty { lock.lock(); let all = told.values.flatMap { $0 }; lock.unlock(); line?.send(all); return }
            for i in stride(from: 0, to: b.count - 2, by: 3) where b[i] >= 0x80 && b[i] < 0xF0 { give(b[i], b[i + 1] & 0x7F, b[i + 2] & 0x7F) }
        }
        MIDIClientCreateWithBlock("\(APP_NAME) Mackie" as CFString, &client, nil)
        let a = MIDISourceCreateWithProtocol(client, MACKIE_NAME as CFString, ._1_0, &toResolve)
        let b = MIDIDestinationCreateWithProtocol(client, MACKIE_NAME as CFString, ._1_0, &fromResolve) { list, _ in receive(list) }
        MIDIObjectSetIntegerProperty(toResolve, kMIDIPropertyUniqueID, 0x44524131)       // the same identity at every start
        MIDIObjectSetIntegerProperty(fromResolve, kMIDIPropertyUniqueID, 0x44524132)
        log("mackie: keeper v\(VERSION) (pid \(getpid())), port \(MACKIE_NAME) \(a == noErr && b == noErr ? "open" : "NOT open (\(a), \(b))")")
        Login.openAppOnce()
        dispatchMain()
    }
    private static func give(_ s: UInt8, _ x: UInt8, _ y: UInt8) {
        var list = MIDIEventList()
        let p = MIDIEventListInit(&list, ._1_0)
        var word = UInt32(0x2) << 28 | UInt32(s) << 16 | UInt32(x) << 8 | UInt32(y)
        _ = MIDIEventListAdd(&list, MemoryLayout<MIDIEventList>.size, p, 0, 1, &word)
        MIDIReceivedEventList(toResolve, &list)
    }
    private static func receive(_ list: UnsafePointer<MIDIEventList>) {
        for packet in list.unsafeSequence() {
            let n = Int(packet.pointee.wordCount)
            let words: [UInt32] = withUnsafeBytes(of: packet.pointee.words) { Array($0.bindMemory(to: UInt32.self).prefix(n)) }
            var i = 0
            while i < words.count {
                let w = words[i], kind = w >> 28
                if kind == 0x2, (w >> 20) & 0xF == 0xE {
                    let m = [UInt8((w >> 16) & 0xFF), UInt8((w >> 8) & 0x7F), UInt8(w & 0x7F)]
                    lock.lock(); told[m[0]] = m; lock.unlock(); line?.send(m)
                }
                i += kind == 0x3 || kind == 0x4 ? 2 : kind == 0x5 ? 4 : 1
            }
        }
    }
}
