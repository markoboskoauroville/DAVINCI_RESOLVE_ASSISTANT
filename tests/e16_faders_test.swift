// The E16's TRACK page without the app, the E16 or Resolve: a made-up console with banks behaves as Resolve was measured
// (hub briefs/FACTS_MCU.md): eight strips, Bank right stops at the last track, a button or a fader is answered a little later.
import Foundation
let APP_NAME = "faders test"
var failed = 0
func check(_ ok: Bool, _ what: String) { if !ok { print("FAIL  \(what)"); failed += 1 } }
func near(_ a: Double?, _ b: Double, _ by: Double = 0.06) -> Bool { a.map { abs($0 - b) <= by } ?? false }

// the table: Resolve's own numbers, there and back
for (v, dB) in E16Faders.TABLE { check(near(E16Faders.dB(v), dB, 0.001) && abs(E16Faders.value(dB) - v) <= 1, "\(v) = \(dB) dB") }
check(near(E16Faders.dB(11936), 0, 0.001) && E16Faders.value(99) == E16Faders.TABLE.last!.0 && E16Faders.value(-200) == E16Faders.TABLE.first!.0, "0 dB, and never outside the table")

// the whole fader as Resolve's own export has it, one value every 128 (tests/test_mackie_port.py curve, 29.12.2026): between the table's points too
let CURVE: [Double] = [-100.0, -98.8, -93.9, -89.0, -84.1, -79.2, -74.3, -69.7, -67.4, -65.1, -62.9, -60.6, -58.3, -56.0, -53.7, -51.4, -49.6, -48.4, -47.3, -46.1, -45.0, -43.9, -42.7, -41.6, -40.4, -39.3, -38.1, -37.0, -35.8, -34.6, -33.5, -32.3, -31.2, -30.0, -28.8, -27.7, -26.5, -25.4, -24.2, -23.0, -21.9, -20.7, -19.8, -19.2, -18.7, -18.2, -17.6, -17.1, -16.5, -16.0, -15.4, -14.8, -14.2, -13.6, -13.0, -12.4, -11.8, -11.2, -10.6, -10.0, -9.7, -9.4, -9.1, -8.8, -8.5, -8.2, -7.9, -7.6, -7.3, -7.0, -6.7, -6.4, -6.1, -5.8, -5.5, -5.2, -4.9, -4.6, -4.3, -4.1, -3.8, -3.5, -3.2, -2.9, -2.6, -2.3, -2.0, -1.7, -1.4, -1.2, -0.9, -0.6, -0.3, 0.0, 0.1, 0.4, 0.7, 1.0, 1.3, 1.6, 1.9, 2.2, 2.5, 2.8, 3.1, 3.4, 3.7, 4.0, 4.3, 4.6, 4.9, 5.2, 5.5, 5.8, 6.1, 6.4, 6.7, 7.0, 7.3, 7.6, 7.9, 8.2, 8.5, 8.8, 9.1, 9.4, 9.7, 10.0, 10.0]
for (i, dB) in CURVE.enumerated() { check(near(E16Faders.dB(min(16383, 128 * i)), dB, 0.11), "\(128 * i) = \(dB) dB in Resolve, the app says \(E16Faders.dB(min(16383, 128 * i)))") }

final class Console {
    var faders: [Int], at = 0, delay = 0.03, now = 100.0, wrong = 0, presses = 0
    var f = E16Faders()
    private var later: [(Double, Int, Int)] = []
    init(_ n: Int) { faders = (0..<n).map { 6000 + $0 * 400 } }
    func report() { for s in 0..<8 where at + s < faders.count { later.append((now + delay, s, faders[at + s])) } }
    func got(_ b: [UInt8]) {
        check(b.count % 3 == 0 && b.allSatisfy { _ in true }, "three-byte messages, as the keeper of v46 takes them")
        for i in stride(from: 0, to: b.count, by: 3) {
            if b[i] == 0x90, b[i + 2] == 0x7F, b[i + 1] == 0x2E { at = max(0, at - 8); presses += 1; report() }
            if b[i] == 0x90, b[i + 2] == 0x7F, b[i + 1] == 0x2F { at = min(at + 8, max(0, faders.count - 8)); presses += 1; report() }
            if b[i] & 0xF0 == 0xE0 {
                let s = Int(b[i] & 0xF); guard at + s < faders.count else { wrong += 1; continue }
                faders[at + s] = Int(b[i + 1]) | Int(b[i + 2]) << 7
                later.append((now + 0.005, s, faders[at + s]))
            }
        }
    }
    func run(_ secs: Double) {
        for _ in 0..<Int(secs / 0.005) {
            now += 0.005
            for l in later where l.0 <= now { f.heard(strip: l.1, value: l.2, at: now) }
            later.removeAll { $0.0 <= now }
            let (b, _) = f.next(at: now)
            if !b.isEmpty { got(b) }
        }
    }
}
for n in [1, 4, 8, 9, 12, 14, 15, 16, 20] {
    let c = Console(n); c.f.tracks(min(n, 16)); c.f.enter(); c.run(1.5)
    let start = c.faders
    for t in 1...min(n, 16) { check(near(c.f.shown(t), E16Faders.dB(start[t - 1])), "\(n) tracks: track \(t) shows its own fader") }
    if n < 16 { check(c.f.shown(n + 1) == nil && !c.f.turn(track: n + 1, 1, at: c.now), "\(n) tracks: the next knob is dark and turns nothing (a bus is not a track)") }
    for t in Array(1...min(n, 16)).reversed() + Array(1...min(n, 16)) {
        let was = c.faders, dB = E16Faders.dB(was[t - 1])
        for _ in 0..<5 { check(c.f.turn(track: t, 2, at: c.now), "taken"); c.run(0.025) }
        c.run(0.6)
        check(near(E16Faders.dB(c.faders[t - 1]), dB + 1), "\(n) tracks: 10 steps on knob \(t) = +1.0 dB, is \(E16Faders.dB(c.faders[t - 1]) - dB)")
        check((0..<n).allSatisfy { $0 == t - 1 || c.faders[$0] == was[$0] }, "\(n) tracks: only track \(t) moved")
    }
    check(c.wrong == 0, "nothing sent to a strip without a track")
}
var c = Console(16); c.f.tracks(16); c.f.enter(); c.run(1.5)
check(c.f.press(track: 9, at: c.now) && c.f.press(track: 1, at: c.now), "presses"); c.run(1)
check(near(E16Faders.dB(c.faders[8]), 0) && near(E16Faders.dB(c.faders[0]), 0), "a press = 0 dB, in both banks")
// moved in Resolve by his mouse, also in the bank that is not up: the next turn starts from where the fader IS, never a jump
c.faders[8] = 5000; c.faders[0] = 7000; c.report(); c.run(0.3)
_ = c.f.turn(track: 1, 1, at: c.now); c.run(0.5); _ = c.f.turn(track: 9, 1, at: c.now); c.run(0.5)
check(near(E16Faders.dB(c.faders[0]), E16Faders.dB(7000) + 0.1) && near(E16Faders.dB(c.faders[8]), E16Faders.dB(5000) + 0.1), "no jump")
// two hands, one knob in each bank
let two = (E16Faders.dB(c.faders[2]), E16Faders.dB(c.faders[12]))
for _ in 0..<20 { _ = c.f.turn(track: 3, 1, at: c.now); _ = c.f.turn(track: 13, -1, at: c.now); c.run(0.03) }; c.run(1)
check(near(E16Faders.dB(c.faders[2]), two.0 + 2) && near(E16Faders.dB(c.faders[12]), two.1 - 2), "two hands in two banks: no step lost")
// another timeline: the bank is found again, nothing of the old one is sent
_ = c.f.turn(track: 2, 5, at: c.now); let kept = c.faders; c.f.tracks(12, other: true); c.faders = Array(kept.prefix(12)); c.at = 4; c.run(1.5)
check(c.faders == Array(kept.prefix(12)), "a turn for the old timeline never lands in the new one")
_ = c.f.turn(track: 12, 10, at: c.now); c.run(0.6)
check(near(E16Faders.dB(c.faders[11]), E16Faders.dB(kept[11]) + 1), "and the knobs find their tracks again")
// no Resolve, nothing heard: nothing is sent, no level invented, and an old turn never lands late
var f = E16Faders(); check(!f.turn(track: 1, 1, at: 5) && f.shown(1) == nil, "tracks not known: no turn")
f.tracks(4); f.enter(); _ = f.next(at: 10); _ = f.next(at: 11); _ = f.turn(track: 1, 3, at: 11)
check(f.next(at: 12).0.isEmpty && f.shown(1) == nil, "fader never told: no move")
f.heard(strip: 0, value: 9000, at: 20)
check(!f.next(at: 21).0.contains(0xE0) && f.dropped == 1, "the turn that waited over 3 s is dropped")

// KNOB 15 turns the knob pages, stops at both ends; each page has its name, its words and its colour
var p = E16KnobPage.clipLevel
check(p.turned(-1) == .clipLevel && p.turned(1) == .trackLevel && p.turned(8) == .trackLevel, "right: the next page, one message = one page")
p = .trackLevel
check(p.turned(1) == .trackLevel && p.turned(-1) == .clipLevel, "left: back; it stops at the end")
check(E16KnobPage.allCases.map(\.rawValue) == ["CLIP LEVEL", "TRACK LEVEL"], "the two pages")
check(Set(E16KnobPage.allCases.map { E16_COLOURS[$0.state]! }).count == 2, "a colour each")
let lines = E16Screen(knobPage: .trackLevel, resolvePage: .fairlight, timecode: "01:00:00:00", cells: []).lines
check(lines[0] == "TRACK LEVEL FAIRLIGHT" && lines[2] == "1-14 FADER  PUSH 0DB ", "the screen says the page and what it does: \(lines)")
if failed > 0 { print("\(failed) FAILED"); exit(1) }
print("faders: ALL PASSED")
