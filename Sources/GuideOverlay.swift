import AppKit
import QuartzCore

// ─────────────────────────────────────────────────────────────────────────────
//  GuideOverlay.swift — the start screen.
//  "Press any button" plus a picture of the keyboard that shows what every key
//  draws, and the list of control keys.
// ─────────────────────────────────────────────────────────────────────────────

final class GuideOverlay {
    let root = CALayer()

    private let backdrop = CALayer()
    private let title = CATextLayer()
    private let panel = CALayer()
    private var bounds = CGRect.zero
    private var scale: CGFloat = 2
    private var lastHue: CGFloat = -1
    private(set) var isVisible = false

    init() {
        root.isHidden = true
        backdrop.backgroundColor = CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.78)
        title.alignmentMode = .center
        title.isWrapped = false
        root.addSublayer(backdrop)
        root.addSublayer(panel)
        root.addSublayer(title)
    }

    func layout(bounds newBounds: CGRect, scale newScale: CGFloat) {
        bounds = newBounds
        scale = newScale
        root.frame = newBounds
        backdrop.frame = root.bounds
        title.contentsScale = newScale
        panel.contentsScale = newScale
    }

    /// Shows the guide with a fresh random title colour and the current option values.
    /// `keepColour` redraws it in the same colour (used while the window is being resized).
    func show(kaleidoscope: Int, speed: CGFloat, keepColour: Bool = false) {
        // A new random colour every time, never close to the previous one.
        var hue = CGFloat.random(in: 0..<1)
        if lastHue >= 0 {
            hue = lastHue + CGFloat.random(in: 0.15...0.85)
            hue -= floor(hue)
            if keepColour { hue = lastHue }
        }
        lastHue = hue

        // Sizes: `unit` is the width of one key in the keyboard picture.
        let panelWidth = min(bounds.width * 0.74, bounds.height * 1.25, 1200)
        let unit = panelWidth / 16.4
        let panelHeight = unit * 9.2
        let fontSize = min(unit * 1.25, bounds.width * 0.075)
        let titleHeight = ceil(fontSize * 1.3)
        let gap = unit * 0.5
        let total = titleHeight + gap + panelHeight
        let top = bounds.midY + total / 2

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        title.string = Config.idleText
        title.font = NSFont.systemFont(ofSize: fontSize, weight: .heavy)
        title.fontSize = fontSize
        title.foregroundColor = hsbColor(hue, 0.8, 1)
        title.frame = CGRect(x: 0, y: top - titleHeight, width: bounds.width, height: titleHeight)
        panel.frame = CGRect(x: bounds.midX - panelWidth / 2, y: top - total,
                             width: panelWidth, height: panelHeight)
        panel.contents = drawPanel(width: panelWidth, height: panelHeight, unit: unit,
                                   kaleidoscope: kaleidoscope, speed: speed)
        root.isHidden = false
        CATransaction.commit()

        let breathe = CABasicAnimation(keyPath: "opacity")
        breathe.fromValue = 1.0
        breathe.toValue = 0.5
        breathe.duration = 1.4
        breathe.autoreverses = true
        breathe.repeatCount = .infinity
        breathe.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        title.add(breathe, forKey: "breathe")
        isVisible = true
    }

    func hide() {
        guard isVisible else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        title.removeAllAnimations()
        root.isHidden = true
        CATransaction.commit()
        isVisible = false
    }

    // MARK: - Drawing the keyboard picture

    private enum Align {
        case left, center, right
    }

    /// Draws one line of text. `y` is the baseline. Returns the text width.
    @discardableResult
    private func text(_ string: String, in ctx: CGContext, x: CGFloat, y: CGFloat, size: CGFloat,
                      weight: NSFont.Weight = .regular, color: NSColor, align: Align = .left) -> CGFloat {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: size, weight: weight),
            .foregroundColor: color,
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: attributes))
        let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        var startX = x
        if align == .center { startX = x - width / 2 }
        if align == .right { startX = x - width }
        ctx.textPosition = CGPoint(x: startX, y: y)
        CTLineDraw(line, ctx)
        return width
    }

    private func drawPanel(width: CGFloat, height: CGFloat, unit u: CGFloat,
                           kaleidoscope: Int, speed: CGFloat) -> CGImage? {
        let pixelsWide = Int(ceil(width * scale))
        let pixelsHigh = Int(ceil(height * scale))
        guard pixelsWide > 0, pixelsHigh > 0,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: pixelsWide, height: pixelsHigh, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                                      | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        ctx.scaleBy(x: scale, y: scale)

        let soft = NSColor(white: 0.72, alpha: 1)
        let dim = NSColor(white: 0.5, alpha: 1)
        let bright = NSColor.white
        let small = u * 0.27

        // ── Keyboard: one cap per key, showing a little drawing of that key's motion.
        //    Lower rows are drawn with a thicker line because their shapes are bigger.
        let keySize = u * 0.9
        let lineWidths: [CGFloat] = [0.016, 0.024, 0.032, 0.042]     // in key widths, per row
        var icons: [Int: CGPath] = [:]             // one little drawing per motion and version
        let iconBox = CGRect(x: -u * 0.27, y: -u * 0.27, width: u * 0.54, height: u * 0.54)
        for key in KeyMap.keys {
            let x = key.x * u
            let y = height - CGFloat(key.row + 1) * u - u * 0.45
            let cap = CGRect(x: x, y: y, width: keySize, height: keySize)
            ctx.addPath(CGPath(roundedRect: cap, cornerWidth: u * 0.16, cornerHeight: u * 0.16, transform: nil))
            ctx.setFillColor(CGColor(srgbRed: 0.11, green: 0.11, blue: 0.13, alpha: 1))
            ctx.fillPath()
            ctx.addPath(CGPath(roundedRect: cap, cornerWidth: u * 0.16, cornerHeight: u * 0.16, transform: nil))
            ctx.setStrokeColor(CGColor(srgbRed: 0.3, green: 0.3, blue: 0.34, alpha: 1))
            ctx.setLineWidth(1)
            ctx.strokePath()

            if let motion = key.motion {
                let icon: CGPath
                let slot = motion.rawValue * 4 + key.variant
                if let cached = icons[slot] {
                    icon = cached
                } else {
                    icon = MotionRunner.icon(for: motion, variant: key.variant, fitting: iconBox)
                    icons[slot] = icon
                }
                ctx.saveGState()
                ctx.translateBy(x: cap.midX + u * 0.04, y: cap.midY - u * 0.07)
                ctx.addPath(icon)
                ctx.setStrokeColor(hsbColor(CGFloat(motion.rawValue) / 12 * 0.9, 0.55, 1))
                ctx.setLineWidth(max(1, u * lineWidths[min(max(key.row, 0), lineWidths.count - 1)]))
                ctx.setLineJoin(.round)
                ctx.setLineCap(.round)
                ctx.strokePath()
                ctx.restoreGState()
            } else {
                // The "surprise" key.
                text("?", in: ctx, x: cap.midX + u * 0.04, y: cap.midY - u * 0.22, size: u * 0.42,
                     weight: .bold, color: bright, align: .center)
            }

            text(key.label.uppercased(), in: ctx, x: cap.minX + u * 0.09, y: cap.maxY - u * 0.26,
                 size: u * 0.19, weight: .semibold, color: NSColor(white: 0.62, alpha: 1))
        }

        // ── Names of the motions, above the column they belong to.
        for key in KeyMap.keys where key.row == 0 {
            let name = key.motion?.name ?? "surprise"
            text(name, in: ctx, x: key.x * u + keySize / 2, y: height - u * 0.3,
                 size: u * 0.2, weight: .medium, color: soft, align: .center)
        }

        // ── Row captions on the right: what going DOWN the keyboard means.
        let captionX = 13.95 * u
        let rowCaptions = ["dots · fastest", "small · fast", "medium", "big · slowest"]
        for (row, caption) in rowCaptions.enumerated() {
            let baseline = height - (CGFloat(row) + 0.6) * u - u * 0.45
            text(caption, in: ctx, x: captionX, y: baseline, size: small, weight: .medium, color: soft)
        }

        // ── Caption under the keyboard.
        let acrossY = height - 4.95 * u
        text("Columns are pattern families.  Each row draws its own version, bigger and slower going down.",
             in: ctx, x: 6.8 * u, y: acrossY, size: small, color: dim, align: .center)

        // ── Control keys.
        let mirrors = kaleidoscope > 1 ? "\(kaleidoscope)" : "off"
        let speedText = speed == floor(speed) ? String(format: "%.0f", Double(speed))
                                              : String(format: "%.2g", Double(speed))
        let items: [(String, String)] = [
            ("Space", "sound mode"),
            ("Enter", "pause / carry on"),
            ("Esc", "stop, back to this menu"),
            ("←  →", "kaleidoscope: \(mirrors)"),
            ("↑  ↓", "speed: ×\(speedText)"),
            ("Delete", "wipe the canvas"),
            ("Shift + key", "add to the picture"),
            ("Option + key", "wireframe trail"),
            ("⌘ I", "AI draws by itself"),
            ("⌃ ⌘ F", "full screen on / off"),
            ("⌘ ,", "settings and AI keys"),
            ("Esc Esc", "leave full screen / quit"),
        ]
        let columnWidth = 13.65 * u / 3 + u * 0.4
        let firstBaseline = height - 6.0 * u
        let lineHeight = u * 0.78
        for (index, item) in items.enumerated() {
            let column = CGFloat(index % 3)
            let row = CGFloat(index / 3)
            let x = column * columnWidth
            let baseline = firstBaseline - row * lineHeight

            // Key name inside a small rounded "pill".
            let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: small, weight: .semibold)]
            let keyWidth = CGFloat(CTLineGetTypographicBounds(
                CTLineCreateWithAttributedString(NSAttributedString(string: item.0, attributes: attributes)),
                nil, nil, nil))
            let pill = CGRect(x: x, y: baseline - small * 0.5, width: keyWidth + small * 1.1, height: small * 1.75)
            ctx.addPath(CGPath(roundedRect: pill, cornerWidth: small * 0.45, cornerHeight: small * 0.45,
                               transform: nil))
            ctx.setFillColor(CGColor(srgbRed: 0.2, green: 0.2, blue: 0.23, alpha: 1))
            ctx.fillPath()
            text(item.0, in: ctx, x: pill.minX + small * 0.55, y: baseline, size: small,
                 weight: .semibold, color: bright)
            text(item.1, in: ctx, x: pill.maxX + small * 0.6, y: baseline, size: small, color: soft)
        }

        return ctx.makeImage()
    }
}
