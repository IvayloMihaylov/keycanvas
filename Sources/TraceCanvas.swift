import AppKit
import QuartzCore

// ─────────────────────────────────────────────────────────────────────────────
//  TraceCanvas.swift — the permanent "ink" a moving shape leaves behind.
//
//  The picture is split into square tiles. Each tile owns a small bitmap and is
//  only created once something is printed on it, so drawing stays fast no matter
//  how long the scribble gets.
//
//  The picture is anchored to the middle of the canvas. Resizing the window, or
//  switching to full screen and back, never erases or moves the ink: the window
//  just shows more or less of the same picture around its centre.
// ─────────────────────────────────────────────────────────────────────────────

final class TraceCanvas {
    let root = CALayer()
    private let content = CALayer()                 // holds the tiles; its (0,0) is the middle of the canvas

    private struct Spot: Hashable {
        let column: Int
        let row: Int
    }

    private final class Tile {
        let layer = CALayer()
        let origin: CGPoint                         // bottom-left corner, in picture coordinates
        let scale: CGFloat                          // pixels per point this tile was created with
        var context: CGContext?
        var dirty = false

        init(origin: CGPoint, scale: CGFloat) {
            self.origin = origin
            self.scale = scale
        }
    }

    private static let tileSize: CGFloat = 128      // points
    /// Each tile reaches this far into its right/top neighbour, so no hairline gaps
    /// can show between tiles when the picture is turned by the kaleidoscope.
    private static let overlap: CGFloat = 1
    private var tiles: [Spot: Tile] = [:]
    private var dirtyTiles: [Tile] = []
    private var scale: CGFloat = 2
    private var size = CGSize.zero
    private var centre = CGPoint.zero               // where the picture's (0,0) sits on the canvas
    /// The picture may extend this far from the centre (kaleidoscope copies can land
    /// outside the window; they are kept in case the window grows, within reason).
    private var limit: CGFloat = 4000

    /// true until something has been printed since the last wipe.
    private(set) var isEmpty = true

    init() {
        root.masksToBounds = true
        root.addSublayer(content)
    }

    /// Call whenever the canvas size or screen scale changes. Keeps the ink.
    func resize(to newSize: CGSize, scale newScale: CGFloat) {
        size = newSize
        scale = max(1, newScale)
        root.frame = CGRect(origin: .zero, size: newSize)
        // The centre is snapped to a whole pixel so the picture stays sharp.
        centre = CGPoint(x: (newSize.width / 2 * scale).rounded() / scale,
                         y: (newSize.height / 2 * scale).rounded() / scale)
        content.bounds = CGRect(x: -centre.x, y: -centre.y, width: newSize.width, height: newSize.height)
        content.position = CGPoint(x: newSize.width / 2, y: newSize.height / 2)
        limit = max(limit, max(newSize.width, newSize.height) * 0.75 + TraceCanvas.tileSize)
    }

    /// Wipes the whole trace.
    func clear() {
        for tile in tiles.values { tile.layer.removeFromSuperlayer() }
        tiles.removeAll()
        dirtyTiles.removeAll()
        isEmpty = true
    }

    private func tile(at spot: Spot) -> Tile {
        if let existing = tiles[spot] { return existing }
        let side = TraceCanvas.tileSize
        let tile = Tile(origin: CGPoint(x: CGFloat(spot.column) * side, y: CGFloat(spot.row) * side), scale: scale)
        tile.layer.frame = CGRect(x: tile.origin.x, y: tile.origin.y,
                                  width: side + TraceCanvas.overlap, height: side + TraceCanvas.overlap)
        tile.layer.contentsScale = scale
        tile.layer.actions = ["contents": NSNull()]
        content.addSublayer(tile.layer)
        tiles[spot] = tile
        return tile
    }

    private func context(for tile: Tile) -> CGContext? {
        if let existing = tile.context { return existing }
        let pixels = Int(ceil((TraceCanvas.tileSize + TraceCanvas.overlap) * tile.scale))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let created = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                                          | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        // From here on the tile can be drawn in picture coordinates (points).
        created.scaleBy(x: tile.scale, y: tile.scale)
        created.translateBy(x: -tile.origin.x, y: -tile.origin.y)
        tile.context = created
        return created
    }

    /// Paints one copy of `path` (placed by `transform`, in canvas coordinates) into the trace.
    /// With `under` set, the new ink goes underneath whatever is already printed,
    /// so pixels that have been printed once never change again.
    func stamp(path: CGPath, transform: CGAffineTransform, color: CGColor, style: ShapeStyle, under: Bool) {
        guard size.width > 0, size.height > 0 else { return }
        let placed = transform.concatenating(CGAffineTransform(translationX: -centre.x, y: -centre.y))
        let pad = style.lineWidth * max(abs(placed.a) + abs(placed.c), 1) + 2
        var box = path.boundingBoxOfPath.applying(placed).insetBy(dx: -pad, dy: -pad)
        box = box.intersection(CGRect(x: -limit, y: -limit, width: 2 * limit, height: 2 * limit))
        guard !box.isNull, !box.isEmpty else { return }
        let side = TraceCanvas.tileSize
        let reach = TraceCanvas.overlap
        let firstColumn = Int(floor((box.minX - reach) / side))
        let lastColumn = Int(floor(box.maxX / side))
        let firstRow = Int(floor((box.minY - reach) / side))
        let lastRow = Int(floor(box.maxY / side))
        guard firstColumn <= lastColumn, firstRow <= lastRow else { return }

        for row in firstRow...lastRow {
            for column in firstColumn...lastColumn {
                let tile = self.tile(at: Spot(column: column, row: row))
                guard let ctx = context(for: tile) else { continue }
                ctx.saveGState()
                ctx.setBlendMode(under ? .destinationOver : .normal)
                ctx.concatenate(placed)
                ctx.addPath(path)
                switch style {
                case .solid:
                    ctx.setFillColor(color)
                    ctx.fillPath(using: .evenOdd)
                case .outline(let width):
                    ctx.setStrokeColor(color)
                    ctx.setLineWidth(width)
                    ctx.setLineJoin(.round)
                    ctx.strokePath()
                }
                ctx.restoreGState()
                if !tile.dirty {
                    tile.dirty = true
                    dirtyTiles.append(tile)
                }
            }
        }
        isEmpty = false
    }

    /// Shows everything painted since the last call. Call once per frame.
    func flush() {
        for tile in dirtyTiles {
            tile.dirty = false
            tile.layer.contents = tile.context?.makeImage()
        }
        dirtyTiles.removeAll(keepingCapacity: true)
    }

    /// A small picture of what is on the canvas right now (the visible part), on the
    /// background colour. `maxSide` is the longer side in pixels.
    func snapshot(maxSide: CGFloat, background: CGColor) -> CGImage? {
        guard size.width > 0, size.height > 0 else { return nil }
        let zoom = maxSide / max(size.width, size.height)
        let width = max(1, Int((size.width * zoom).rounded()))
        let height = max(1, Int((size.height * zoom).rounded()))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue
                                      | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        ctx.setFillColor(background)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.interpolationQuality = .medium
        ctx.scaleBy(x: zoom, y: zoom)
        ctx.translateBy(x: centre.x, y: centre.y)
        let side = TraceCanvas.tileSize + TraceCanvas.overlap
        let visible = CGRect(x: -centre.x, y: -centre.y, width: size.width, height: size.height)
        for tile in tiles.values {
            let frame = CGRect(x: tile.origin.x, y: tile.origin.y, width: side, height: side)
            guard frame.intersects(visible), let image = tile.context?.makeImage() else { continue }
            ctx.draw(image, in: frame)
        }
        return ctx.makeImage()
    }
}
