import AppKit

// ─────────────────────────────────────────────────────────────────────────────
//  Motion.swift — the "equations" that steer a shape.
//
//  Each keyboard column uses one of these. A motion never decides where the
//  shape starts or which way it first points (those are random); it decides
//  what the shape tries to draw from there: a spiral, a zigzag, a flower …
//
//  Every motion comes in four versions, one per keyboard row, so no two keys
//  draw the same thing: the column picks the family (spiral, zigzag …) and the
//  row picks the version of it (round spiral, shell spiral, five-cornered
//  spiral, spiral winding inward). The versions are listed in `versions` below.
//
//  All motions are written as "how much do I turn after moving this far", so
//  the pattern keeps its proportions at any speed.
// ─────────────────────────────────────────────────────────────────────────────

enum Motion: Int, CaseIterable {
    case straight       // dead straight, bounces off the edges like a billiard ball
    case zigzag         // sharp left-right-left-right corners
    case wave           // smooth snake-like wave
    case loops          // a chain of loops, like a stretched spring
    case spiral         // winds outward into a spiral, runs off, starts the next spiral
    case squares        // right-angle turns that grow into a square spiral
    case star           // long straight strokes that build a slowly turning star
    case flower         // petals around a centre, like a spirograph
    case eights         // figure-eights that slowly rotate
    case orbit          // circles the middle of the screen, drifting in and out like a record groove
    case scribble       // wanders at random with smooth curves
    case lightning      // straight dashes with sudden random corners

    var name: String {
        switch self {
        case .straight: return "straight"
        case .zigzag: return "zigzag"
        case .wave: return "wave"
        case .loops: return "loops"
        case .spiral: return "spiral"
        case .squares: return "squares"
        case .star: return "star"
        case .flower: return "flower"
        case .eights: return "eights"
        case .orbit: return "orbit"
        case .scribble: return "scribble"
        case .lightning: return "lightning"
        }
    }

    /// The four versions of this motion, in keyboard-row order (number row first).
    var versions: [String] {
        switch self {
        case .straight: return ["straight lines", "staircase steps", "ricochets at random angles", "wide arcs"]
        case .zigzag: return ["even zigzag", "sawtooth", "square battlements", "zigzag that grows"]
        case .wave: return ["smooth snake", "fine ripple", "deep river bends", "wave that swells and fades"]
        case .loops: return ["spring loops", "cursive curls", "tight coil", "loops that grow and shrink"]
        case .spiral: return ["round spiral", "shell spiral", "five-cornered spiral", "spiral winding inward"]
        case .squares: return ["square spiral", "triangle spiral", "hexagon spiral", "right-angle maze"]
        case .star: return ["five-point star", "sunburst of rays", "seven-point star", "turning triangle"]
        case .flower: return ["many-petal daisy", "six-petal flower", "ring of circles", "three-petal clover"]
        case .eights: return ["chain of eights", "propeller of eights", "pretzel knots", "nested eights"]
        case .orbit: return ["round orbit", "five-lobed orbit", "oval orbit", "three-cornered orbit"]
        case .scribble: return ["smooth wander", "tight scrawl", "lazy drift", "curls"]
        case .lightning: return ["random dashes", "forward bolt", "sharp shards", "swinging arcs"]
        }
    }
}

/// A small random generator that can be given a fixed seed (used for the guide pictures).
struct SeededRandom: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

/// Moves one point along a motion, step by step.
struct MotionRunner {
    let motion: Motion
    let variant: Int                            // 0…3: which version of the motion (see Motion.versions)
    private(set) var position: CGPoint
    private(set) var heading: CGFloat           // radians, 0 = right, anticlockwise positive
    private(set) var distance: CGFloat = 0      // total points travelled
    private(set) var area: CGRect               // the point bounces off the edges of this rectangle
    let reach: CGFloat                          // overall size of the pattern, in points
    let gap: CGFloat                            // spacing between the arms of spirals, in points

    private var hand: CGFloat                   // +1 turns anticlockwise, -1 clockwise
    private var local: CGFloat = 0              // distance since the current figure began
    private var nextTurn: CGFloat = 0           // distance at which the next corner happens
    private var flip: CGFloat = 1
    private var leg = 0
    private var curvature: CGFloat = 0
    private var targetRadius: CGFloat = 0
    private var radialDirection: CGFloat = 1
    private var coast: CGFloat = 0              // points left to travel straight after a bounce
    private var phase: CGFloat = 0              // running angle, for versions whose rhythm changes as they go
    private var bias: CGFloat = 0               // steady pull to one side (curls)
    private var random: SeededRandom

    init(motion: Motion, variant: Int = 0, start: CGPoint, heading: CGFloat, area: CGRect,
         reach: CGFloat, gap: CGFloat, clockwise: Bool, seed: UInt64) {
        self.motion = motion
        self.variant = min(max(variant, 0), 3)
        self.position = start
        self.heading = heading
        self.area = area
        self.reach = max(10, reach)
        self.gap = max(4, gap)
        self.hand = clockwise ? -1 : 1
        self.random = SeededRandom(seed: seed)

        let degrees = CGFloat.pi / 180
        switch motion {
        case .straight:
            if self.variant == 1 { nextTurn = 0.7 * self.reach }
        case .zigzag:
            switch self.variant {
            case 1:
                self.heading -= hand * 25 * degrees
                nextTurn = 1.5 * self.reach
            case 2:
                nextTurn = 0.6 * self.reach
            case 3:
                self.heading -= hand * 50 * degrees
                nextTurn = 0.15 * self.reach
            default:
                self.heading -= hand * 50 * degrees
                nextTurn = 0.6 * self.reach
            }
        case .squares:
            nextTurn = squareStep
        case .star:
            nextTurn = starPlan.leg
        case .scribble:
            if self.variant == 3 {
                bias = hand / (0.35 * self.reach)
                nextTurn = CGFloat.random(in: 1.5...5, using: &random) * self.reach
            }
        case .lightning:
            switch self.variant {
            case 1: nextTurn = CGFloat.random(in: 0.25...0.9, using: &random) * self.reach
            case 2: nextTurn = CGFloat.random(in: 0.8...2.2, using: &random) * self.reach
            case 3:
                curvature = hand / (0.8 * self.reach)
                nextTurn = CGFloat.random(in: 0.5...1.8, using: &random) * self.reach
            default: nextTurn = CGFloat.random(in: 0.4...1.6, using: &random) * self.reach
            }
        default:
            break
        }
    }

    /// Star versions: corner angle in degrees, stroke length, strokes per star.
    private var starPlan: (corner: CGFloat, leg: CGFloat, strokes: Int) {
        switch variant {
        case 1: return (172, 2.4 * reach, 45)       // a sunburst of thin rays
        case 2: return (156, 2.6 * reach, 14)       // seven points
        case 3: return (126, 2.4 * reach, 10)       // a triangle that turns a little on every lap
        default: return (148, 2.6 * reach, 12)      // five points
        }
    }

    /// The window was resized: bounce off the new edges from now on.
    mutating func setArea(_ newArea: CGRect) {
        area = newArea
        position = CGPoint(x: min(max(position.x, newArea.minX), newArea.maxX),
                           y: min(max(position.y, newArea.minY), newArea.maxY))
    }

    private var squareStep: CGFloat { max(gap, 0.3 * reach) }

    private var spiralLimit: CGFloat {
        max(gap * 2, min(1.1 * reach, min(area.width, area.height) * 0.33))
    }

    /// Moves `ds` points along the pattern.
    mutating func advance(by ds: CGFloat) {
        guard ds > 0 else { return }
        var turn: CGFloat = 0

        // Just after a bounce the shape runs straight for a moment, so a pattern
        // can never get stuck wriggling against an edge.
        let coasting = coast > 0 && motion != .orbit
        if coasting {
            coast -= ds
        }

        if !coasting {
            turn = steer(ds)
        }

        heading += turn
        var x = position.x + cos(heading) * ds
        var y = position.y + sin(heading) * ds

        // Bounce off the edges. A bounce mirrors the pattern, so left turns become right turns.
        var bounced = false
        var inward = CGVector.zero          // points away from the edge that was hit
        if x < area.minX {
            x = 2 * area.minX - x
            heading = CGFloat.pi - heading
            bounced = true
            inward.dx = 1
        } else if x > area.maxX {
            x = 2 * area.maxX - x
            heading = CGFloat.pi - heading
            bounced = true
            inward.dx = -1
        }
        if y < area.minY {
            y = 2 * area.minY - y
            heading = -heading
            bounced = true
            inward.dy = 1
        } else if y > area.maxY {
            y = 2 * area.maxY - y
            heading = -heading
            bounced = true
            inward.dy = -1
        }
        if bounced, motion != .orbit {
            hand = -hand
            if coast <= 0 {
                coast = 0.7 * reach
            }
            if motion == .straight, variant == 2 {
                // Ricochet: leave the edge at a random angle instead of like a billiard ball.
                heading = atan2(inward.dy, inward.dx) + CGFloat.random(in: -1.2...1.2, using: &random)
            }
        }
        if !coasting {
            local += ds
        }
        position = CGPoint(x: min(max(x, area.minX), area.maxX),
                           y: min(max(y, area.minY), area.maxY))
        distance += ds
    }

    /// How much to turn (in radians) over the next `ds` points. One block per motion,
    /// one line or case per version.
    private mutating func steer(_ ds: CGFloat) -> CGFloat {
        let degrees = CGFloat.pi / 180
        let fullTurn = 2 * CGFloat.pi
        var turn: CGFloat = 0

        switch motion {
        case .straight:
            switch variant {
            case 1:
                // Staircase: left, right, left, right by 90°.
                if local >= nextTurn {
                    turn = hand * flip * 90 * degrees
                    flip = -flip
                    nextTurn += 0.7 * reach
                }
            case 3:
                // Wide arcs: too wide to close into a circle, so they always reach an edge.
                turn = hand * ds / max(2.2 * reach, 0.75 * min(area.width, area.height))
            default:
                break       // 0 = dead straight; 2 = ricochet (handled where the bounce happens)
            }

        case .zigzag:
            if local >= nextTurn {
                switch variant {
                case 1:
                    // Sawtooth: a long stroke, then a short steep one.
                    turn = hand * flip * 130 * degrees
                    flip = -flip
                    leg += 1
                    nextTurn += (leg % 2 == 0 ? 1.5 : 0.45) * reach
                case 2:
                    // Battlements: up, along, down, along.
                    let pattern: [CGFloat] = [1, -1, -1, 1]
                    turn = hand * pattern[leg % 4] * 90 * degrees
                    leg += 1
                    nextTurn += 0.6 * reach
                case 3:
                    // Every stroke a little longer than the last, then it starts small again.
                    turn = hand * flip * 100 * degrees
                    flip = -flip
                    leg += 1
                    var length = 0.3 * reach * (1 + 0.4 * CGFloat(leg))
                    if length > 2.4 * reach {
                        leg = 0
                        length = 0.3 * reach
                    }
                    nextTurn += length
                default:
                    turn = hand * flip * 100 * degrees
                    flip = -flip
                    nextTurn += 1.2 * reach
                }
            }

        case .wave:
            // heading = swing × sin(distance): a smooth snake.
            switch variant {
            case 1:
                let k = fullTurn / (0.9 * reach)
                turn = hand * 35 * degrees * k * cos(k * local) * ds
            case 2:
                let k = fullTurn / (4 * reach)
                turn = hand * 115 * degrees * k * cos(k * local) * ds
            case 3:
                // The swing itself grows and dies away every six waves.
                let k = fullTurn / (1.6 * reach)
                let m = k / 6
                let swing = 80 * degrees * (0.5 - 0.5 * cos(m * local))
                let swingChange = 80 * degrees * 0.5 * m * sin(m * local)
                turn = hand * (swingChange * sin(k * local) + swing * k * cos(k * local)) * ds
            default:
                let k = fullTurn / (2.5 * reach)
                turn = hand * 60 * degrees * k * cos(k * local) * ds
            }

        case .loops:
            // A circle whose tightness pulses once per lap, so each lap lands a little further on.
            switch variant {
            case 1:
                let k = 1 / (0.3 * reach)
                turn = hand * k * (1 + 1.6 * cos(k * local)) * ds
            case 2:
                let k = 1 / (0.5 * reach)
                turn = hand * k * (1 + 0.2 * cos(k * local)) * ds
            case 3:
                let size = 0.6 + 0.8 * (0.5 - 0.5 * cos(local / (2.2 * reach)))
                let k = 1 / (0.42 * reach * size)
                phase += k * ds
                turn = hand * k * (1 + 0.6 * cos(phase)) * ds
            default:
                let k = 1 / (0.42 * reach)
                turn = hand * k * (1 + 0.6 * cos(k * local)) * ds
            }

        case .spiral:
            let limit = spiralLimit
            let b = gap / fullTurn
            var radius: CGFloat
            var finished = false
            switch variant {
            case 1:
                // Shell: the arms get further apart as it grows.
                let c: CGFloat = 0.2
                let stretch = sqrt(1 + c * c)
                radius = gap * 0.3 + local * c / stretch
                turn = hand * ds / (radius * stretch)
                finished = radius >= limit
            case 2:
                // Five soft corners on every lap.
                radius = sqrt(2 * b * local + gap * gap * 0.25)
                let base = ds / radius
                phase += base
                turn = hand * base * (1 + 0.85 * cos(5 * phase))
                finished = radius >= limit
            case 3:
                // Starts wide and winds inward to a point. The first lap is made to fit
                // between the edges, so the whole spiral stays on the canvas.
                if local == 0 || targetRadius == 0 {
                    let nx = cos(heading + hand * CGFloat.pi / 2)
                    let ny = sin(heading + hand * CGFloat.pi / 2)
                    var widest = limit
                    widest = min(widest, (position.x - area.minX) / max(0.001, 1 - nx))
                    widest = min(widest, (area.maxX - position.x) / max(0.001, 1 + nx))
                    widest = min(widest, (position.y - area.minY) / max(0.001, 1 - ny))
                    widest = min(widest, (area.maxY - position.y) / max(0.001, 1 + ny))
                    targetRadius = max(widest * 0.97, gap * 1.2)
                }
                radius = sqrt(max(0, targetRadius * targetRadius - 2 * b * local))
                if radius <= gap * 0.5 {
                    finished = true
                } else {
                    turn = hand * ds / radius
                }
            default:
                // Archimedean spiral: the radius grows by `gap` on every lap.
                radius = sqrt(2 * b * local + gap * gap * 0.25)
                turn = hand * ds / radius
                finished = radius >= limit
            }
            if finished {
                // Done: run straight to a fresh spot, then start the next spiral.
                coast = limit * 1.3
                local = 0
                phase = 0
                targetRadius = 0
            }

        case .squares:
            if local >= nextTurn {
                if variant == 3 {
                    // Maze: right-angle turns, left or right at random.
                    turn = (Bool.random(using: &random) ? 1 : -1) * 90 * degrees
                    nextTurn = local + CGFloat(Int.random(in: 1...4, using: &random)) * squareStep
                } else {
                    // A spiral with corners: 4 sides, 3 sides or 6 sides.
                    let corner: CGFloat = variant == 1 ? 120 : (variant == 2 ? 60 : 90)
                    let growEvery = variant == 1 ? 1 : (variant == 2 ? 3 : 2)
                    let step = variant == 1 ? squareStep * 0.9 : squareStep
                    let biggest = (variant == 1 ? 3.0 : (variant == 2 ? 1.5 : 2.2)) * reach
                    turn = hand * corner * degrees
                    leg += 1
                    var length = CGFloat(leg / growEvery + 1) * step
                    if length > biggest {
                        // Big enough: run straight to a fresh spot, then start a new one.
                        leg = 0
                        length = step
                        coast = 2.5 * reach
                    }
                    nextTurn = local + length
                }
            }

        case .star:
            if local >= nextTurn {
                // The corner is a few degrees off a perfect star, so the star slowly rotates.
                let plan = starPlan
                turn = hand * plan.corner * degrees
                nextTurn = local + plan.leg
                leg += 1
                if leg % plan.strokes == 0 {
                    // Star finished: run straight to a fresh spot and draw the next one.
                    coast = 3 * reach
                }
            }

        case .flower:
            if variant == 2 {
                // A small circle that rides around a bigger one: a ring of circles.
                let k = 1 / (0.45 * reach)
                let slow = k * 8 / 9
                turn = hand * (k + 0.5 * slow * cos(slow * local)) * ds
                if local >= 9 * fullTurn / slow {
                    coast = 2.5 * reach
                    local = 0
                }
            } else {
                // A steady turn plus a big swing: petals around a centre that slowly shifts.
                var petalsPerLap: CGFloat = 6.2     // 1: six petals
                var swing: CGFloat = 1.9
                var length = 2 * reach
                var petals: CGFloat = 13
                if variant == 0 {
                    petalsPerLap = 12.4; swing = 2.2; length = 2.4 * reach; petals = 25    // daisy
                } else if variant == 3 {
                    petalsPerLap = 3.08; length = 2.6 * reach; petals = 7                   // clover
                }
                let k = fullTurn / length
                let steady = (fullTurn / petalsPerLap) / length
                turn = hand * (steady + swing * k * cos(k * local)) * ds
                if local >= petals * length {
                    // Flower finished: run straight to a fresh spot and grow the next one.
                    coast = 2.5 * reach
                    local = 0
                }
            }

        case .eights where variant == 3:
            // Nested eights: each one bigger than the last, all crossing at the same point.
            let length = (2.5 + 1.3 * CGFloat(leg)) * reach
            let k = fullTurn / length
            turn = hand * 2.405 * k * cos(phase) * ds
            phase += k * ds
            if phase >= fullTurn {
                phase -= fullTurn
                leg += 1
                if leg >= 4 {
                    leg = 0
                    coast = 2.5 * reach
                }
            }

        case .eights:
            // A big swing folds the wave back over itself into figure-eights.
            var swing: CGFloat = 2.25           // 0: a chain of eights
            var length = 6 * reach
            var steady: CGFloat = 0             // extra turn per eight, so the eights fan round a centre
            var count: CGFloat = 0              // eights per figure (0 = an endless chain)
            switch variant {
            case 1:
                swing = 2.405; length = 5 * reach; steady = fullTurn / 5.15; count = 11     // propeller
            case 2:
                swing = 5.52; length = 9 * reach; steady = fullTurn / 3.1; count = 7        // pretzel knots
            default:
                break
            }
            let k = fullTurn / length
            turn = hand * (steady / length + swing * k * cos(k * local)) * ds
            if count > 0, local >= count * length {
                coast = 2.5 * reach
                local = 0
            }

        case .orbit:
            steerAroundCentre(ds)

        case .scribble:
            // The amount of turning drifts at random, smoothly.
            var memory = 0.5 * reach
            var strength = 1 / (0.3 * reach)
            switch variant {
            case 1:
                memory = 0.15 * reach; strength = 1 / (0.12 * reach)       // tight scrawl
            case 2:
                memory = 1.6 * reach; strength = 1 / (0.9 * reach)         // lazy drift
            case 3:
                strength = 1 / (0.7 * reach)                               // curls: a steady pull that swaps sides
                if local >= nextTurn {
                    bias = -bias
                    nextTurn = local + CGFloat.random(in: 1.5...5, using: &random) * reach
                }
            default:
                break
            }
            curvature += -curvature / memory * ds + strength * sqrt(2 * ds / memory) * gaussian()
            turn = (curvature + bias) * ds

        case .lightning:
            switch variant {
            case 1:
                // Forward bolt: small corners, left then right, so it keeps heading one way.
                if local >= nextTurn {
                    turn = hand * flip * CGFloat.random(in: 30...75, using: &random) * degrees
                    flip = -flip
                    nextTurn = local + CGFloat.random(in: 0.25...0.9, using: &random) * reach
                }
            case 2:
                // Shards: long strokes that almost double back.
                if local >= nextTurn {
                    let side: CGFloat = Bool.random(using: &random) ? 1 : -1
                    turn = side * CGFloat.random(in: 150...172, using: &random) * degrees
                    nextTurn = local + CGFloat.random(in: 0.8...2.2, using: &random) * reach
                }
            case 3:
                // Swinging arcs: each stroke is a curve, tighter or wider at random.
                if local >= nextTurn {
                    let side: CGFloat = Bool.random(using: &random) ? 1 : -1
                    curvature = side / (CGFloat.random(in: 0.3...1.5, using: &random) * reach)
                    nextTurn = local + CGFloat.random(in: 0.5...1.8, using: &random) * reach
                }
                turn = curvature * ds
            default:
                if local >= nextTurn {
                    let side: CGFloat = Bool.random(using: &random) ? 1 : -1
                    turn = side * CGFloat.random(in: 40...150, using: &random) * degrees
                    nextTurn = local + CGFloat.random(in: 0.4...1.6, using: &random) * reach
                }
            }
        }
        return turn
    }

    /// Orbit: aim along a circle around the middle of the area, whose radius slowly grows and shrinks.
    /// Versions 1–3 squeeze the circle into five lobes, an oval, or three soft corners.
    private mutating func steerAroundCentre(_ ds: CGFloat) {
        let dx = position.x - area.midX
        let dy = position.y - area.midY
        let radius = max(1, hypot(dx, dy))
        let outer = max(gap, min(area.width, area.height) / 2)
        let inner = min(outer * 0.5, max(gap * 0.6, 10))
        if targetRadius == 0 {
            targetRadius = min(max(radius, inner), outer)
        }
        targetRadius += radialDirection * gap * ds / (2 * CGFloat.pi * max(targetRadius, gap))
        if targetRadius >= outer {
            targetRadius = outer
            radialDirection = -1
        } else if targetRadius <= inner {
            targetRadius = inner
            radialDirection = 1
        }
        let outward = atan2(dy, dx)
        var wantedRadius = targetRadius
        let lobes: CGFloat = variant == 1 ? 5 : (variant == 2 ? 2 : (variant == 3 ? 3 : 0))
        if lobes > 0 {
            let depth: CGFloat = variant == 1 ? 0.22 : (variant == 2 ? 0.38 : 0.3)
            wantedRadius = targetRadius * (1 + depth * cos(lobes * outward)) / (1 + depth)
        }
        let correction = min(1, max(-1, (wantedRadius - radius) / max(20, gap))) * CGFloat.pi / 3
        let wanted = outward + hand * (CGFloat.pi / 2 - correction)
        var delta = (wanted - heading).truncatingRemainder(dividingBy: 2 * CGFloat.pi)
        if delta > CGFloat.pi { delta -= 2 * CGFloat.pi }
        if delta < -CGFloat.pi { delta += 2 * CGFloat.pi }
        let limit = ds / max(8, gap * 0.25)
        heading += min(limit, max(-limit, delta))
    }

    private mutating func gaussian() -> CGFloat {
        let u1 = CGFloat.random(in: 0.0001...1, using: &random)
        let u2 = CGFloat.random(in: 0...1, using: &random)
        return sqrt(-2 * log(u1)) * cos(2 * CGFloat.pi * u2)
    }

    // MARK: - Small pictures of each motion (for the guide)

    /// The outline of a short run of one version of a motion, scaled to fit inside `box`.
    static func icon(for motion: Motion, variant: Int = 0, fitting box: CGRect) -> CGPath {
        let reach: CGFloat = 100
        let gap: CGFloat = 26
        var room = CGRect(x: 0, y: 0, width: 100_000, height: 100_000)
        var start = CGPoint(x: 50_000, y: 50_000)
        var heading: CGFloat = 0.35
        let v = min(max(variant, 0), 3)

        // How far to run so the picture shows the idea: one number per version.
        let lengths: [CGFloat]
        switch motion {
        case .straight:
            lengths = [1750, 900, 1750, 1500]
            if v != 1 {
                room = CGRect(x: 0, y: 0, width: 330, height: 250)
                start = CGPoint(x: 20, y: 60)
                heading = 0.72
            }
        case .zigzag: lengths = [900, 1000, 900, 1400]
        case .wave: lengths = [640, 400, 1300, 960]
        case .loops: lengths = [1150, 1000, 1900, 1800]
        case .spiral:
            lengths = [1450, 520, 1450, 1300]
            room = CGRect(x: 0, y: 0, width: 400, height: 400)
            start = v == 3 ? CGPoint(x: 240, y: 85) : CGPoint(x: 200, y: 200)
        case .squares: lengths = [1650, 1500, 1350, 1500]
        case .star: lengths = [1300, 10800, 1820, 2400]
        case .flower: lengths = [3000, 1280, 2860, 1040]
        case .eights: lengths = [1200, 2500, 2700, 1780]
        case .orbit:
            lengths = [2500, 2500, 2500, 2500]
            room = CGRect(x: 0, y: 0, width: 300, height: 300)
            start = CGPoint(x: 165, y: 150)
        case .scribble: lengths = [1000, 600, 1600, 1500]
        case .lightning: lengths = [1300, 900, 1500, 1400]
        }
        let total = lengths[v]

        var runner = MotionRunner(motion: motion, variant: v, start: start, heading: heading, area: room,
                                  reach: reach, gap: gap, clockwise: false, seed: 11)
        var points: [CGPoint] = [runner.position]
        while runner.distance < total {
            runner.advance(by: 2)
            points.append(runner.position)
        }

        var minX = CGFloat.greatestFiniteMagnitude
        var minY = CGFloat.greatestFiniteMagnitude
        var maxX = -CGFloat.greatestFiniteMagnitude
        var maxY = -CGFloat.greatestFiniteMagnitude
        for p in points {
            minX = min(minX, p.x)
            minY = min(minY, p.y)
            maxX = max(maxX, p.x)
            maxY = max(maxY, p.y)
        }
        let scale = min(box.width / max(1, maxX - minX), box.height / max(1, maxY - minY))
        let offsetX = box.midX - (minX + maxX) / 2 * scale
        let offsetY = box.midY - (minY + maxY) / 2 * scale
        let path = CGMutablePath()
        for (i, p) in points.enumerated() {
            let q = CGPoint(x: p.x * scale + offsetX, y: p.y * scale + offsetY)
            if i == 0 {
                path.move(to: q)
            } else {
                path.addLine(to: q)
            }
        }
        return path
    }
}
