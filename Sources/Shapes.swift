import AppKit

// ─────────────────────────────────────────────────────────────────────────────
//  Shapes.swift — the shape library and the per-key preset type.
//  All shapes are drawn around (0,0) and fit inside a circle of `radius`.
//  Coordinates are y-up: 0° points right, 90° points up.
// ─────────────────────────────────────────────────────────────────────────────

enum ShapeKind {
    case circle
    case ring(thickness: CGFloat)              // thickness as a fraction of the radius
    case polygon(sides: Int)
    case roundedSquare
    case diamond
    case star(points: Int, inner: CGFloat)     // inner = depth of the notches (0…1)
    case cross
    case heart
    case crescent
    case flower(petals: Int)
    case gear(teeth: Int)
    case arrow
    case capsule
    case drop
    case bolt

    // Handy names for common polygons.
    static let triangle = ShapeKind.polygon(sides: 3)
    static let square = ShapeKind.polygon(sides: 4)
    static let pentagon = ShapeKind.polygon(sides: 5)
    static let hexagon = ShapeKind.polygon(sides: 6)
    static let octagon = ShapeKind.polygon(sides: 8)

    func path(radius r: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let tau = CGFloat.pi * 2

        func addPolyline(_ points: [CGPoint]) {
            guard let first = points.first else { return }
            path.move(to: first)
            for p in points.dropFirst() {
                path.addLine(to: p)
            }
            path.closeSubpath()
        }

        func scaled(_ unit: [(CGFloat, CGFloat)]) -> [CGPoint] {
            unit.map { CGPoint(x: $0.0 * r, y: $0.1 * r) }
        }

        switch self {
        case .circle:
            path.addEllipse(in: CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r))

        case .ring(let thickness):
            let inner = r * (1 - min(0.95, max(0.05, thickness)))
            path.addEllipse(in: CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r))
            path.addEllipse(in: CGRect(x: -inner, y: -inner, width: 2 * inner, height: 2 * inner))

        case .polygon(let sides):
            let n = max(3, sides)
            // Odd counts get a point on top; even counts get a flat top.
            let start = CGFloat.pi / 2 + (n % 2 == 0 ? CGFloat.pi / CGFloat(n) : 0)
            var points: [CGPoint] = []
            for i in 0..<n {
                let a = start + tau * CGFloat(i) / CGFloat(n)
                points.append(CGPoint(x: cos(a) * r, y: sin(a) * r))
            }
            addPolyline(points)

        case .roundedSquare:
            let s = r * 0.8
            path.addRoundedRect(in: CGRect(x: -s, y: -s, width: 2 * s, height: 2 * s),
                                cornerWidth: s * 0.35, cornerHeight: s * 0.35)

        case .diamond:
            addPolyline(scaled([(0, 1), (0.62, 0), (0, -1), (-0.62, 0)]))

        case .star(let points, let inner):
            let n = max(3, points)
            let k = min(0.95, max(0.1, inner))
            var vertices: [CGPoint] = []
            for i in 0..<(n * 2) {
                let a = CGFloat.pi / 2 + tau * CGFloat(i) / CGFloat(n * 2)
                let radius = i % 2 == 0 ? r : r * k
                vertices.append(CGPoint(x: cos(a) * radius, y: sin(a) * radius))
            }
            addPolyline(vertices)

        case .cross:
            let a: CGFloat = 0.3
            addPolyline(scaled([(-a, 1), (a, 1), (a, a), (1, a), (1, -a), (a, -a),
                                (a, -1), (-a, -1), (-a, -a), (-1, -a), (-1, a), (-a, a)]))

        case .heart:
            var points: [CGPoint] = []
            let steps = 72
            for i in 0..<steps {
                let t = tau * CGFloat(i) / CGFloat(steps)
                let s = sin(t)
                let x = 16 * s * s * s
                let y = 13 * cos(t) - 5 * cos(2 * t) - 2 * cos(3 * t) - cos(4 * t)
                points.append(CGPoint(x: x * r / 17, y: (y + 2.5) * r / 17))
            }
            addPolyline(points)

        case .crescent:
            // Big circle with a smaller circle bitten out of its right side.
            let d: CGFloat = 0.45          // centre of the bite
            let q: CGFloat = 0.85          // radius of the bite
            let xi = (d * d + 1 - q * q) / (2 * d)
            let yi = sqrt(max(0, 1 - xi * xi))
            let alpha = atan2(yi, xi)
            let beta = atan2(yi, xi - d)
            path.move(to: CGPoint(x: xi * r, y: yi * r))
            path.addArc(center: .zero, radius: r, startAngle: alpha, endAngle: tau - alpha, clockwise: false)
            path.addArc(center: CGPoint(x: d * r, y: 0), radius: q * r,
                        startAngle: tau - beta, endAngle: beta, clockwise: true)
            path.closeSubpath()

        case .flower(let petals):
            let n = CGFloat(max(2, petals))
            var points: [CGPoint] = []
            let steps = 240
            for i in 0..<steps {
                let t = tau * CGFloat(i) / CGFloat(steps)
                let radius = r * (0.42 + 0.58 * abs(cos(n * t / 2)))
                points.append(CGPoint(x: cos(t) * radius, y: sin(t) * radius))
            }
            addPolyline(points)

        case .gear(let teeth):
            let n = max(4, teeth)
            let step = tau / CGFloat(n)
            let inner = r * 0.74
            var points: [CGPoint] = []
            for i in 0..<n {
                let a = step * CGFloat(i)
                points.append(CGPoint(x: cos(a) * inner, y: sin(a) * inner))
                points.append(CGPoint(x: cos(a + step * 0.18) * r, y: sin(a + step * 0.18) * r))
                points.append(CGPoint(x: cos(a + step * 0.5) * r, y: sin(a + step * 0.5) * r))
                points.append(CGPoint(x: cos(a + step * 0.68) * inner, y: sin(a + step * 0.68) * inner))
            }
            addPolyline(points)
            let hole = r * 0.3
            path.addEllipse(in: CGRect(x: -hole, y: -hole, width: 2 * hole, height: 2 * hole))

        case .arrow:
            addPolyline(scaled([(0, 1), (0.75, 0.05), (0.3, 0.05), (0.3, -0.9),
                                (-0.3, -0.9), (-0.3, 0.05), (-0.75, 0.05)]))

        case .capsule:
            path.addRoundedRect(in: CGRect(x: -0.45 * r, y: -r, width: 0.9 * r, height: 2 * r),
                                cornerWidth: 0.44 * r, cornerHeight: 0.44 * r)

        case .drop:
            let c = CGPoint(x: 0, y: -0.4 * r)
            let q = 0.6 * r
            path.move(to: CGPoint(x: 0, y: r))
            path.addCurve(to: CGPoint(x: q, y: c.y),
                          control1: CGPoint(x: 0.1 * r, y: 0.6 * r),
                          control2: CGPoint(x: q, y: 0.1 * r))
            path.addArc(center: c, radius: q, startAngle: 0, endAngle: CGFloat.pi, clockwise: true)
            path.addCurve(to: CGPoint(x: 0, y: r),
                          control1: CGPoint(x: -q, y: 0.1 * r),
                          control2: CGPoint(x: -0.1 * r, y: 0.6 * r))
            path.closeSubpath()

        case .bolt:
            addPolyline(scaled([(0.3, 1), (-0.55, -0.1), (-0.05, -0.1),
                                (-0.3, -1), (0.55, 0.15), (0.05, 0.15)]))
        }
        return path
    }
}

/// How a shape is painted.
enum ShapeStyle {
    case solid
    case outline(CGFloat)      // line width in points

    var lineWidth: CGFloat {
        if case .outline(let width) = self { return width }
        return 0
    }
}

/// Everything about how one launched shape looks and how fast it goes.
struct ShapePreset {
    var shape: ShapeKind
    var size: CGFloat          // radius in points
    var speed: CGFloat         // points per second
    var spin: CGFloat          // degrees per second (+ anticlockwise, − clockwise, 0 = none)
    var pulse: CGFloat         // breathing amount: 0 = none, 0.3 = grows/shrinks by 30 %
    var pulseRate: CGFloat     // breaths per second
    var colors: [RGB]          // palette the shape blends through
    var colorRate: CGFloat     // laps of the palette per second
    var style: ShapeStyle      // .solid or .outline(lineWidth)
    var facesTravel: Bool      // true = the top of the shape points along its travel direction
}
