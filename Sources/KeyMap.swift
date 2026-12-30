import AppKit
import Carbon.HIToolbox

// ─────────────────────────────────────────────────────────────────────────────
//  KeyMap.swift — ★ EDIT THIS FILE TO CUSTOMISE KEYS ★
//
//  The keyboard is a map. Where a key sits decides what it does:
//
//    DOWN the keyboard  (rows)     →  bigger and slower
//        1 2 3 …   tiny dots, fastest
//        Q W E …   small shapes, fast
//        A S D …   medium shapes
//        Z X C …   big shapes, slowest
//
//    ACROSS the keyboard (columns) →  the motion "equation": what the shape
//                                     tries to draw (straight, zigzag, spiral …)
//
//    Every row also draws its own VERSION of the column's motion (for the spiral
//    column: round spiral, shell spiral, five-cornered spiral, spiral winding
//    inward), so no two keys draw the same thing.
//
//  Colour, shape, start point and first direction are a surprise on every press.
//
//  1. Change a whole row      → edit `rows`
//  2. Change a whole column   → edit `columns`
//  3. Change one single key   → add a line to `overrides`
//  4. Change the shapes that can turn up → edit `shapes`
// ─────────────────────────────────────────────────────────────────────────────

/// Settings shared by every key in one keyboard row.
struct RowStyle {
    var size: CGFloat          // radius in points
    var speed: CGFloat         // points per second
    var reach: CGFloat         // how big the motion pattern is drawn, in points
    var dots: Bool             // true = every key in this row draws with a plain dot

    /// The same row, sized for a canvas of this size: shrunk in step with a small window,
    /// and with the pattern kept small enough that whole figures fit between the edges.
    func fitted(to canvas: CGSize) -> RowStyle {
        let shortSide = min(canvas.width, canvas.height)
        let fit = min(1, max(0.3, shortSide / Config.fullSizeCanvas))
        var row = self
        row.size = size * fit
        row.speed = speed * fit
        let room = shortSide - 2 * (row.size * Config.shapeScale * 1.1 + 6)
        row.reach = max(30, min(reach * fit, room * 0.36))
        return row
    }
}

/// One shape that can turn up, and how it behaves while it moves.
struct ShapeLook {
    var shape: ShapeKind
    var spin: CGFloat          // degrees per second the shape itself rotates
    var pulse: CGFloat         // breathing amount (0.3 = ±30 % size)
    var pulseRate: CGFloat     // breaths per second
    var facesTravel: Bool      // true = shape points where it is going

    init(_ shape: ShapeKind, spin: CGFloat = 0, pulse: CGFloat = 0, pulseRate: CGFloat = 1,
         facesTravel: Bool = false) {
        self.shape = shape
        self.spin = spin
        self.pulse = pulse
        self.pulseRate = pulseRate
        self.facesTravel = facesTravel
    }
}

/// Colour helpers.
enum Palette {
    static let rainbow: [RGB] = [0xFF0000, 0xFF8000, 0xFFFF00, 0x00FF00, 0x00FFFF, 0x0000FF, 0xFF00FF]

    /// Three neighbouring colours around one hue (0…1). Used when Config.randomColors is false.
    static func around(hue: CGFloat) -> [RGB] {
        [RGB(hue: hue, saturation: 0.88, brightness: 1),
         RGB(hue: hue + 0.07, saturation: 0.80, brightness: 1),
         RGB(hue: hue - 0.04, saturation: 0.50, brightness: 1)]
    }
}

/// One physical key: where it sits and which motion it uses.
struct KeySpec {
    let code: UInt16           // hardware key code (position on the keyboard, not the letter)
    let label: String          // what is printed on the key
    let row: Int               // 0 = number row … 3 = bottom letter row
    let x: CGFloat             // horizontal position in key widths (0 = far left)
    let column: Int            // 0 = the 1/Q/A/Z column … 11; -1 = the extra key on the far left
    let motion: Motion?        // nil = "surprise": a random motion on every press
    let variant: Int           // 0…3: which version of the motion this key draws (see Motion.versions)
}

enum KeyMap {

    // ── 1. ROWS: top of the keyboard → bottom ────────────────────────────────
    static let rows: [RowStyle] = [
        RowStyle(size: 6, speed: 1200, reach: 110, dots: true),      // 1 2 3 4 5 6 7 8 9 0 - =
        RowStyle(size: 22, speed: 700, reach: 150, dots: false),     // Q W E R T Y U I O P [ ]
        RowStyle(size: 48, speed: 440, reach: 260, dots: false),     // A S D F G H J K L ; ' \
        RowStyle(size: 90, speed: 280, reach: 380, dots: false),     // Z X C V B N M , . /
    ]

    // ── 2. COLUMNS: left → right. One motion per column (see Motion.swift) ────
    static let columns: [Motion] = [
        .straight,      //  1 Q A Z
        .zigzag,        //  2 W S X
        .wave,          //  3 E D C
        .loops,         //  4 R F V
        .spiral,        //  5 T G B
        .squares,       //  6 Y H N
        .star,          //  7 U J M
        .flower,        //  8 I K ,
        .eights,        //  9 O L .
        .orbit,         //  0 P ; /
        .scribble,      //  - [ '
        .lightning,     //  = ] \
    ]
    //  The extra key at the far left (§ at the top, ` next to Z on UK keyboards) is
    //  "surprise": it picks one of the motions above at random each time.

    // ── 2b. VERSIONS: every row draws its own version of the column's motion ──
    //  The four versions of each motion are listed in Motion.swift (`versions`).
    //  true  = number row draws version 1, Q row version 2, A row version 3, Z row version 4
    //  false = every row draws version 1, only bigger and slower
    static let rowVersions = true

    // ── 3. OVERRIDES: give one key a different motion ─────────────────────────
    //  Use the character printed on the key. Example:   "g": .flower,
    static let overrides: [String: Motion] = [:]

    // ── 4. SHAPES that can turn up (the number row always uses a dot) ─────────
    static let shapes: [ShapeLook] = [
        ShapeLook(.circle, pulse: 0.25, pulseRate: 1.5),
        ShapeLook(.circle),
        ShapeLook(.triangle, spin: 120),
        ShapeLook(.square, spin: -90),
        ShapeLook(.pentagon, spin: 100),
        ShapeLook(.hexagon, pulse: 0.2, pulseRate: 2),
        ShapeLook(.star(points: 5, inner: 0.45), spin: 180),
        ShapeLook(.star(points: 4, inner: 0.4), spin: -140),
        ShapeLook(.diamond, spin: -150),
        ShapeLook(.cross, spin: 220),
        ShapeLook(.heart, pulse: 0.2, pulseRate: 2.4, facesTravel: true),
        ShapeLook(.flower(petals: 6), spin: 90),
        ShapeLook(.ring(thickness: 0.3), pulse: 0.3, pulseRate: 1.2),
        ShapeLook(.gear(teeth: 9), spin: -200),
        ShapeLook(.drop, facesTravel: true),
        ShapeLook(.arrow, facesTravel: true),
    ]

    // ─────────────────────────────────────────────────────────────────────────
    //  Everything below builds the keys from the tables above.
    // ─────────────────────────────────────────────────────────────────────────

    /// true on keyboards with the extra key next to the left Shift (UK and most European layouts).
    static let isISO: Bool = Int(KBGetLayoutType(Int16(LMGetKbdType()))) == Int(kKeyboardISO)

    private static let numberKeys: [(UInt16, String)] = [
        (18, "1"), (19, "2"), (20, "3"), (21, "4"), (23, "5"), (22, "6"),
        (26, "7"), (28, "8"), (25, "9"), (29, "0"), (27, "-"), (24, "="),
    ]
    private static let topKeys: [(UInt16, String)] = [
        (12, "q"), (13, "w"), (14, "e"), (15, "r"), (17, "t"), (16, "y"),
        (32, "u"), (34, "i"), (31, "o"), (35, "p"), (33, "["), (30, "]"),
    ]
    private static let homeKeys: [(UInt16, String)] = [
        (0, "a"), (1, "s"), (2, "d"), (3, "f"), (5, "g"), (4, "h"),
        (38, "j"), (40, "k"), (37, "l"), (41, ";"), (39, "'"), (42, "\\"),
    ]
    private static let bottomKeys: [(UInt16, String)] = [
        (6, "z"), (7, "x"), (8, "c"), (9, "v"), (11, "b"),
        (45, "n"), (46, "m"), (43, ","), (47, "."), (44, "/"),
    ]

    /// Every shape key, in keyboard order.
    static let keys: [KeySpec] = buildKeys()

    private static let byCode: [UInt16: KeySpec] = {
        var table: [UInt16: KeySpec] = [:]
        for key in keys { table[key.code] = key }
        return table
    }()

    static func key(forCode code: UInt16) -> KeySpec? {
        byCode[code]
    }

    private static func buildKeys() -> [KeySpec] {
        var result: [KeySpec] = []

        func add(_ code: UInt16, _ label: String, row: Int, x: CGFloat, column: Int) {
            var motion: Motion? = nil
            if column >= 0, !columns.isEmpty {
                motion = columns[column % columns.count]
            }
            if let override = overrides[label] {
                motion = override
            }
            result.append(KeySpec(code: code, label: label, row: row, x: x, column: column, motion: motion,
                                  variant: rowVersions ? row : 0))
        }

        // Number row. The key left of "1" is § on UK keyboards and ` on US keyboards.
        if isISO {
            add(10, "§", row: 0, x: 0, column: -1)
        } else {
            add(50, "`", row: 0, x: 0, column: -1)
        }
        for (i, key) in numberKeys.enumerated() {
            add(key.0, key.1, row: 0, x: CGFloat(i + 1), column: i)
        }
        for (i, key) in topKeys.enumerated() {
            add(key.0, key.1, row: 1, x: 1.5 + CGFloat(i), column: i)
        }
        for (i, key) in homeKeys.enumerated() {
            add(key.0, key.1, row: 2, x: 1.75 + CGFloat(i), column: i)
        }
        // UK keyboards have one more key, `, between the left Shift and Z.
        if isISO {
            add(50, "`", row: 3, x: 1.25, column: -1)
        }
        for (i, key) in bottomKeys.enumerated() {
            add(key.0, key.1, row: 3, x: 2.25 + CGFloat(i), column: i)
        }
        return result
    }
}
