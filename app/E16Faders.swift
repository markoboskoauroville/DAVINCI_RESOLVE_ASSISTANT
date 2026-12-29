// E16Faders.swift: the TRACK page of the E16 (v47, DRA-P1): the level knobs move the faders of the audio tracks over the Mackie port
// (Mackie.swift). Marko, 29.12.2026: "15 knob is for turning around the pages." No device, no MIDI and no Resolve in here:
// tests/test_e16_knobs.sh runs it alone. Used by E16Clip.swift, under its lock.
// A Mackie console has EIGHT strips. Measured (hub briefs/FACTS_MCU.md): Bank right moves them 8 tracks on but stops at the last track
// (12 tracks: 5 to 12), Bank left goes back. A fader message is a position, not a step: so a turn always starts from the position
// Resolve itself told for that strip, after the bank change has settled; never told = nothing is moved, there is no jump.
import Foundation

struct E16Faders {
    /// fader position -> dB: the bends of the whole fader of Resolve 21.2.2, measured every 128 positions in its own export
    /// (29.12.2026, tests/test_mackie_port.py curve; every measured value within 0.1 dB, tests/e16_faders_test.swift). Resolve tells
    /// positions in steps of 16; it says 11936 for a fader at 0.0
    static let TABLE: [(Int, Double)] = [
        (0, -100), (128, -98.8), (768, -74.3), (896, -69.7), (1920, -51.4), (2048, -49.6), (4096, -31.2), (5248, -20.7),
        (5376, -19.8), (6400, -15.4), (7552, -10.0), (11264, -1.4), (11936, 0.0), (12032, 0.1), (16256, 10.0),
    ]
    static func dB(_ v: Int) -> Double {
        guard let i = TABLE.firstIndex(where: { v <= $0.0 }) else { return TABLE.last!.1 }
        guard i > 0 else { return TABLE[0].1 }
        let (a, b) = (TABLE[i - 1], TABLE[i])
        return a.1 + (b.1 - a.1) * Double(v - a.0) / Double(b.0 - a.0)
    }
    static func value(_ dB: Double) -> Int {
        guard let i = TABLE.firstIndex(where: { dB <= $0.1 }) else { return TABLE.last!.0 }
        guard i > 0 else { return TABLE[0].0 }
        let (a, b) = (TABLE[i - 1], TABLE[i])
        return a.0 + Int((Double(b.0 - a.0) * (dB - a.1) / (b.1 - a.1)).rounded())
    }

    /// after a bank button Resolve tells the new positions; until then no strip is believed
    static let SETTLE = 0.15
    private static let left: [UInt8] = [0x90, 0x2E, 0x7F, 0x90, 0x2E, 0], right: [UInt8] = [0x90, 0x2F, 0x7F, 0x90, 0x2F, 0]

    private struct Order { var steps = 0, zero = false, at = 0.0, n = 0 }
    private var waiting: [Int: Order] = [:]                 // by track
    private var strips = [Int?](repeating: nil, count: 8)   // what Resolve told last for each strip, whatever bank is up
    private var known: [Int: Double] = [:]                  // by track, dB
    private var mine: [Int: (dB: Double, at: Double)] = [:] // just set here: its echo is still on the way
    private var count = 0                                   // audio tracks, 16 at most; 0 = not known
    private var bank: Int?                                  // 0 or 1; nil = not known
    private var ready = 0.0                                 // the strips are believed from here on
    private var fresh = false                               // the bank has just been changed: its strips are to be read
    private var toRead: Set<Int> = []
    private(set) var dropped = 0

    /// the tracks of the timeline; other = another timeline: what was known or turned belongs to the old one
    mutating func tracks(_ n: Int, other: Bool = false) {
        let n = min(16, n)
        guard n != count || other else { return }
        count = n; waiting = [:]; enter()
    }
    /// the page is shown: the bank is found again and all faders are read
    mutating func enter() {
        bank = nil; known = [:]; mine = [:]
        toRead = count > 8 ? [0, 1] : [0]
    }
    /// Resolve quit: its positions are not true any more
    mutating func gone() { let d = dropped; self = E16Faders(); dropped = d }

    private func bankOf(_ track: Int) -> Int { track <= 8 ? 0 : 1 }
    private func first(_ bank: Int) -> Int { bank == 0 ? 1 : min(8, count - 8) + 1 }    // the track on strip 1
    private func at(_ strip: Int) -> Int? {
        guard let bank else { return nil }
        let t = first(bank) + strip
        return t <= count ? t : nil                         // behind the last track stand the buses: not touched
    }

    mutating func heard(strip s: Int, value: Int, at t: Double) {
        guard strips.indices.contains(s) else { return }
        strips[s] = value
        if t >= ready, !fresh, let track = at(s) { known[track] = E16Faders.dB(value) }
    }
    /// false = no such track, nothing is kept
    mutating func turn(track: Int, _ step: Int, at t: Double) -> Bool {
        guard track <= count else { return false }
        var o = waiting[track] ?? Order(at: t)
        o.steps += step; o.n += 1; waiting[track] = o
        return true
    }
    mutating func press(track: Int, at t: Double) -> Bool {
        guard track <= count else { return false }
        waiting[track] = Order(zero: true, at: t, n: 1)
        return true
    }

    /// what goes to Resolve now, and when to ask again (nil = nothing waits)
    mutating func next(at t: Double) -> (bytes: [UInt8], again: Double?) {
        for (track, o) in waiting where t - o.at > E16_FRESH { dropped += o.n; waiting[track] = nil }
        guard count > 0, !toRead.isEmpty || !waiting.isEmpty else { return ([], nil) }
        guard let up = bank else { return press(0, E16Faders.left + E16Faders.left, at: t) }
        if t < ready { return ([], ready) }
        if fresh {
            fresh = false; toRead.remove(up)
            for s in 0..<8 { if let track = at(s), let v = strips[s] { known[track] = E16Faders.dB(v) } }
        }
        var out: [UInt8] = []
        for (track, o) in waiting.sorted(by: { $0.key < $1.key }) where bankOf(track) == up {
            guard let base = o.zero ? 0 : level(track, at: t) else { continue }     // not told yet: it waits, at most E16_FRESH
            let dB = max(E16Faders.TABLE[0].1, min(E16Faders.TABLE.last!.1, base + Double(o.steps) * E16_DB_PER_STEP))
            let s = UInt8(track - first(up)), v = E16Faders.value(dB)
            out += [0x90, 0x68 + s, 0x7F, 0xE0 + s, UInt8(v & 0x7F), UInt8(v >> 7), 0x90, 0x68 + s, 0]     // touched, set, let go
            known[track] = dB; mine[track] = (dB, t); waiting[track] = nil
        }
        if !out.isEmpty { return (out, t) }
        let other = 1 - up
        if toRead.contains(other) || waiting.keys.contains(where: { bankOf($0) == other }) {
            return press(other, other == 0 ? E16Faders.left : E16Faders.right, at: t)
        }
        return ([], waiting.isEmpty ? nil : t + 0.1)
    }
    private mutating func press(_ to: Int, _ button: [UInt8], at t: Double) -> (bytes: [UInt8], again: Double?) {
        bank = to; fresh = true; ready = t + E16Faders.SETTLE
        return (button, ready)
    }

    private func level(_ track: Int, at t: Double) -> Double? {
        if let m = mine[track], t - m.at < 0.5 { return m.dB }      // finer than the echo, so no part of a step is lost
        return known[track]
    }
    /// the fader with the turns on their way; nil = no such track, or not told yet
    func shown(_ track: Int) -> Double? {
        guard track <= count, let v = known[track] else { return nil }
        let o = waiting[track] ?? Order()
        return max(E16Faders.TABLE[0].1, min(E16Faders.TABLE.last!.1, (o.zero ? 0 : v) + Double(o.steps) * E16_DB_PER_STEP))
    }
}
