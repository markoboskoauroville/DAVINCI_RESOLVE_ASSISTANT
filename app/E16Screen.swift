// E16Screen.swift: the E16's own screen, all of it: which knob page he is on and what its knobs do. Marko, 29.12.2026: "you must write
// in the matrix screen exactly on which page I am and what this page is doing." The screen has 128 x 64 pixels; the device's own
// LABELS message puts only a 16-character title and 16 cells of 4 on it, so the picture is drawn here (OLED FRAMEBUFFER, 06 02):
// eight lines of 21 characters. Font and pixels from OXI_CONTROLLER app/Screen.swift. No device in here: tests/test_e16_knobs.sh.
import Foundation

/// The knob pages: the name is line 1 of the screen, `job` says what the level knobs do there. A new page is one more case.
enum E16KnobPage: String, CaseIterable {
    case clipLevel = "CLIP LEVEL", trackLevel = "TRACK LEVEL"
    /// its colour (E16_COLOURS) and its short word, on ring 15 and in the window
    var state: E16State { self == .clipLevel ? .clip : .track }
    /// one message of knob 15 = one page, whatever its size (the E16's acceleration); at the first and the last page it stops
    func turned(_ step: Int) -> E16KnobPage {
        let all = E16KnobPage.allCases, i = all.firstIndex(of: self)! + step.signum()
        return all.indices.contains(i) ? all[i] : self
    }
    /// at most 21 characters; the knobs' numbers come from the table in E16Knobs.swift
    var job: String {
        let k = (0..<16).filter { e16SetsLevel(control: $0) }.map { $0 + 1 }
        switch self {
        case .clipLevel: return "\(k.first!)-\(k.last!) CLIP DB PUSH 0DB"
        case .trackLevel: return "\(k.first!)-\(k.last!) FADER  PUSH 0DB"
        }
    }
}
/// knobs 15 and 16, the same on every knob page: turn = the knob page, press = Edit / Fairlight; turn left J, press play / stop, turn right L
let E16_SPECIAL_JOBS = "\(E16_PAGE_KNOB) PAGE  \(E16_PLAY_KNOB) J/PLAY/L"

struct E16Screen: Equatable {
    static let columns = 21, left = 1                       // 21 characters of 6 pixels, from pixel 1
    let knobPage: E16KnobPage, resolvePage: E16State?, timecode: String, cells: [String]

    /// 1 the knob page and Resolve's page, 2 the timecode, 3 the level knobs, 4-7 the sixteen cells in the knobs' places, 8 knobs 15 and 16
    var lines: [String] {
        let page = resolvePage?.page.uppercased() ?? ""
        let gap = max(1, E16Screen.columns - knobPage.rawValue.count - page.count)
        let grid = (0..<4).map { r in
            " " + (0..<4).map { c in E16Screen.pad(r * 4 + c < cells.count ? cells[r * 4 + c] : "", 4) }.joined(separator: " ")
        }
        let time = String(repeating: " ", count: max(0, (E16Screen.columns - timecode.count) / 2)) + timecode
        return ([knobPage.rawValue + String(repeating: " ", count: gap) + page, time, knobPage.job] + grid + [E16_SPECIAL_JOBS])
            .map { E16Screen.pad($0, E16Screen.columns) }
    }
    static func pad(_ s: String, _ n: Int) -> String { String((s + String(repeating: " ", count: n)).prefix(n)) }

    /// the whole picture: 8 pages of 128 bytes, bit 0 = the top row of a page. Lit letters only (a lit bar outshines the
    /// name on it, seen 29.12.2026); lines 2 to 8 stand one pixel lower, so the name has two dark rows under it
    var message: [UInt8] {
        var out = [UInt8](repeating: 0, count: 1024)
        for (n, line) in lines.enumerated() {
            for (i, ch) in line.uppercased().enumerated() {
                for (y, bits) in (E16Screen.font[ch] ?? E16Screen.font["?"]!).enumerated() {
                    for (x, b) in bits.enumerated() where b == "#" { out[n * 128 + E16Screen.left + i * 6 + x] |= 1 << UInt8(n == 0 ? y : y + 1) }
                }
            }
        }
        return E16Message.sysex([0x06, 0x02], out)
    }

    // the 5x7 font
    static let font: [Character: [String]] = {
        let rows: [(Character, String)] = [
            ("A", ".###.|#...#|#...#|#####|#...#|#...#|#...#"), ("B", "####.|#...#|#...#|####.|#...#|#...#|####."),
            ("C", ".###.|#...#|#....|#....|#....|#...#|.###."), ("D", "###..|#..#.|#...#|#...#|#...#|#..#.|###.."),
            ("E", "#####|#....|#....|####.|#....|#....|#####"), ("F", "#####|#....|#....|####.|#....|#....|#...."),
            ("G", ".###.|#...#|#....|#.###|#...#|#...#|.####"), ("H", "#...#|#...#|#...#|#####|#...#|#...#|#...#"),
            ("I", ".###.|..#..|..#..|..#..|..#..|..#..|.###."), ("J", "..###|...#.|...#.|...#.|...#.|#..#.|.##.."),
            ("K", "#...#|#..#.|#.#..|##...|#.#..|#..#.|#...#"), ("L", "#....|#....|#....|#....|#....|#....|#####"),
            ("M", "#...#|##.##|#.#.#|#.#.#|#...#|#...#|#...#"), ("N", "#...#|#...#|##..#|#.#.#|#..##|#...#|#...#"),
            ("O", ".###.|#...#|#...#|#...#|#...#|#...#|.###."), ("P", "####.|#...#|#...#|####.|#....|#....|#...."),
            ("Q", ".###.|#...#|#...#|#...#|#.#.#|#..#.|.##.#"), ("R", "####.|#...#|#...#|####.|#.#..|#..#.|#...#"),
            ("S", ".####|#....|#....|.###.|....#|....#|####."), ("T", "#####|..#..|..#..|..#..|..#..|..#..|..#.."),
            ("U", "#...#|#...#|#...#|#...#|#...#|#...#|.###."), ("V", "#...#|#...#|#...#|#...#|#...#|.#.#.|..#.."),
            ("W", "#...#|#...#|#...#|#.#.#|#.#.#|#.#.#|.#.#."), ("X", "#...#|#...#|.#.#.|..#..|.#.#.|#...#|#...#"),
            ("Y", "#...#|#...#|.#.#.|..#..|..#..|..#..|..#.."), ("Z", "#####|....#|...#.|..#..|.#...|#....|#####"),
            ("0", ".###.|#...#|#..##|#.#.#|##..#|#...#|.###."), ("1", "..#..|.##..|..#..|..#..|..#..|..#..|.###."),
            ("2", ".###.|#...#|....#|...#.|..#..|.#...|#####"), ("3", "#####|...#.|..#..|...#.|....#|#...#|.###."),
            ("4", "...#.|..##.|.#.#.|#..#.|#####|...#.|...#."), ("5", "#####|#....|####.|....#|....#|#...#|.###."),
            ("6", "..##.|.#...|#....|####.|#...#|#...#|.###."), ("7", "#####|....#|...#.|..#..|.#...|.#...|.#..."),
            ("8", ".###.|#...#|#...#|.###.|#...#|#...#|.###."), ("9", ".###.|#...#|#...#|.####|....#|...#.|.##.."),
            (" ", ".....|.....|.....|.....|.....|.....|....."), ("-", ".....|.....|.....|#####|.....|.....|....."),
            ("+", ".....|..#..|..#..|#####|..#..|..#..|....."), (".", ".....|.....|.....|.....|.....|.##..|.##.."),
            (":", ".....|.##..|.##..|.....|.##..|.##..|....."), ("/", "....#|....#|...#.|..#..|.#...|#....|#...."),
            ("<", "...#.|..#..|.#...|#....|.#...|..#..|...#."), (">", ".#...|..#..|...#.|....#|...#.|..#..|.#..."),
            ("?", ".###.|#...#|....#|...#.|..#..|.....|..#.."), ("!", "..#..|..#..|..#..|..#..|..#..|.....|..#.."),
            ("%", "##..#|##..#|...#.|..#..|.#...|#..##|#..##"), ("#", ".#.#.|.#.#.|#####|.#.#.|#####|.#.#.|.#.#."),
            ("=", ".....|.....|#####|.....|#####|.....|....."), ("(", "...#.|..#..|.#...|.#...|.#...|..#..|...#."),
            (")", ".#...|..#..|...#.|...#.|...#.|..#..|.#..."), ("·", ".....|.....|.....|..#..|.....|.....|....."),
            ("'", "..#..|..#..|.#...|.....|.....|.....|....."), (",", ".....|.....|.....|.....|.##..|..#..|.#..."),
            ("&", ".##..|#..#.|#.#..|.#...|#.#.#|#..#.|.##.#"), ("*", ".....|#.#.#|.###.|#####|.###.|#.#.#|....."),
            (";", ".....|.##..|.##..|.....|.##..|..#..|.#..."), ("~", ".....|.....|.#..#|#.##.|.....|.....|....."),
        ]
        var f: [Character: [String]] = [:]
        for (c, s) in rows { f[c] = s.split(separator: "|").map(String.init) }
        return f
    }()
}
