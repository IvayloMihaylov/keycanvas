import AppKit

// ─────────────────────────────────────────────────────────────────────────────
//  Support.swift — small colour and maths helpers.
// ─────────────────────────────────────────────────────────────────────────────

/// A plain sRGB colour. Can be written as a hex number: `0xFF8800`.
struct RGB: ExpressibleByIntegerLiteral {
    var r: CGFloat
    var g: CGFloat
    var b: CGFloat

    init(r: CGFloat, g: CGFloat, b: CGFloat) {
        self.r = r
        self.g = g
        self.b = b
    }

    init(_ hex: UInt32) {
        self.r = CGFloat((hex >> 16) & 0xFF) / 255
        self.g = CGFloat((hex >> 8) & 0xFF) / 255
        self.b = CGFloat(hex & 0xFF) / 255
    }

    init(integerLiteral value: UInt32) {
        self.init(value)
    }

    /// Hue, saturation and brightness, each 0…1 (hue wraps around).
    init(hue: CGFloat, saturation: CGFloat, brightness: CGFloat) {
        let sat = min(1, max(0, saturation))
        let val = min(1, max(0, brightness))
        let hh = (hue - floor(hue)) * 6
        let f = hh - floor(hh)
        let p = val * (1 - sat)
        let q = val * (1 - sat * f)
        let t = val * (1 - sat * (1 - f))
        switch Int(hh) % 6 {
        case 0: self.init(r: val, g: t, b: p)
        case 1: self.init(r: q, g: val, b: p)
        case 2: self.init(r: p, g: val, b: t)
        case 3: self.init(r: p, g: q, b: val)
        case 4: self.init(r: t, g: p, b: val)
        default: self.init(r: val, g: p, b: q)
        }
    }

    var cgColor: CGColor {
        CGColor(srgbRed: r, green: g, blue: b, alpha: 1)
    }

    var nsColor: NSColor {
        NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
    }

    /// The same colour, darker (factor 0…1).
    func scaled(_ factor: CGFloat) -> RGB {
        RGB(r: r * factor, g: g * factor, b: b * factor)
    }

    func mixed(with other: RGB, _ t: CGFloat) -> RGB {
        RGB(r: r + (other.r - r) * t, g: g + (other.g - g) * t, b: b + (other.b - b) * t)
    }

    /// Smoothly travels through a palette. `phase` 0→1 is one full lap (and it wraps).
    static func blend(_ colors: [RGB], at phase: CGFloat) -> RGB {
        guard let first = colors.first else { return RGB(0xFFFFFF) }
        guard colors.count > 1 else { return first }
        let x = (phase - floor(phase)) * CGFloat(colors.count)
        let i = min(Int(x), colors.count - 1)
        let j = (i + 1) % colors.count
        let f = x - floor(x)
        let eased = f * f * (3 - 2 * f)
        return colors[i].mixed(with: colors[j], eased)
    }
}

/// Hue/saturation/brightness (each 0…1, hue wraps) → CGColor.
func hsbColor(_ h: CGFloat, _ s: CGFloat, _ v: CGFloat, alpha: CGFloat = 1) -> CGColor {
    let sat = clamp01(s)
    let val = clamp01(v)
    let hh = (h - floor(h)) * 6
    let i = Int(hh) % 6
    let f = hh - floor(hh)
    let p = val * (1 - sat)
    let q = val * (1 - sat * f)
    let t = val * (1 - sat * (1 - f))
    var r = val
    var g = t
    var b = p
    switch i {
    case 1: r = q; g = val; b = p
    case 2: r = p; g = val; b = t
    case 3: r = p; g = q; b = val
    case 4: r = t; g = p; b = val
    case 5: r = val; g = p; b = q
    default: break
    }
    return CGColor(srgbRed: r, green: g, blue: b, alpha: alpha)
}

func clamp01(_ x: CGFloat) -> CGFloat { min(1, max(0, x)) }
func clamp01(_ x: Float) -> Float { min(1, max(0, x)) }

/// Moves `current` toward `target` with separate rise/fall time constants (seconds).
func follow(_ current: CGFloat, _ target: CGFloat, dt: CGFloat, attack: CGFloat, release: CGFloat) -> CGFloat {
    let tau = max(0.0001, target > current ? attack : release)
    return current + (target - current) * (1 - exp(-dt / tau))
}
