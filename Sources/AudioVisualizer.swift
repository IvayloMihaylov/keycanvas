import AppKit
import QuartzCore

// ─────────────────────────────────────────────────────────────────────────────
//  AudioVisualizer.swift — the Live Audio Mode drawing.
//
//  What reacts to what:
//    • Centre blob      size ← loudness + bass · outline wobble ← spectrum · colour ← pitch
//    • Ring of bars     length ← spectrum · rotation ← mids · colour ← brightness (centroid)
//    • Orbiting shapes  three families (bass / mid / treble): speed, size and orbit ← their band,
//                       each leaving a fading trail, mirrored like a kaleidoscope
//    • Ripples          one expanding ring per sudden peak
//    • Silence          everything slows, shrinks and dims until sound returns
// ─────────────────────────────────────────────────────────────────────────────

final class AudioVisualizer {
    let root = CALayer()

    private let core = CAShapeLayer()
    private var barLayers: [CAShapeLayer] = []
    private let replicator = CAReplicatorLayer()
    private var orbiters: [Orbiter] = []
    private var ripples: [Ripple] = []

    private var size = CGSize(width: 100, height: 100)
    private var centre = CGPoint(x: 50, y: 50)
    private var minSide: CGFloat = 100
    private var unit: CGFloat = 1

    // Smoothed sound signature
    private var level: CGFloat = 0
    private var bass: CGFloat = 0
    private var mid: CGFloat = 0
    private var treble: CGFloat = 0
    private var centroid: CGFloat = 0.4
    private var presence: CGFloat = 0
    private var spectrum: [CGFloat]

    private var time: CGFloat = 0
    private var hueDrift: CGFloat = 0.55
    private var pitchHue: CGFloat = 0.6
    private var coreAngle: CGFloat = 0
    private var barsAngle: CGFloat = 0
    private var lastOnsetCount = 0

    private static let trailGhosts = 12
    private static let trailSpacing = 2                 // history samples between ghosts
    private static let trailStep: CGFloat = 1.0 / 60.0  // seconds between history samples
    private var trailClock: CGFloat = 0

    private struct TrailSample {
        var position: CGPoint
        var rotation: CGFloat
        var scale: CGFloat
        var alpha: CGFloat
    }

    private final class Orbiter {
        let band: Int
        let orbit: CGFloat          // orbit radius as a fraction of the short screen side
        let direction: CGFloat
        let baseSpeed: CGFloat      // radians per second in near-silence
        let speedGain: CGFloat      // extra radians per second at full band energy
        let hueOffset: CGFloat
        let head = CAShapeLayer()
        var ghosts: [CAShapeLayer] = []
        var angle: CGFloat
        var rotation: CGFloat = 0
        var history: [TrailSample] = []

        init(band: Int, orbit: CGFloat, direction: CGFloat, baseSpeed: CGFloat, speedGain: CGFloat,
             hueOffset: CGFloat, startAngle: CGFloat, shape: ShapeKind, radius: CGFloat) {
            self.band = band
            self.orbit = orbit
            self.direction = direction
            self.baseSpeed = baseSpeed
            self.speedGain = speedGain
            self.hueOffset = hueOffset
            self.angle = startAngle
            let path = shape.path(radius: radius)
            head.path = path
            for _ in 0..<AudioVisualizer.trailGhosts {
                let ghost = CAShapeLayer()
                ghost.path = path
                ghost.isHidden = true
                ghosts.append(ghost)
            }
        }
    }

    private final class Ripple {
        let layer = CAShapeLayer()
        var age: CGFloat = 0
        var life: CGFloat = 1.4
        var strength: CGFloat = 0
        var hue: CGFloat = 0
        var active = false
    }

    init() {
        spectrum = [CGFloat](repeating: 0, count: max(4, Config.audioSpectrumBands))
        root.isHidden = true

        // Back → front: ripples, bars, orbiters, centre blob.
        for _ in 0..<6 {
            let ripple = Ripple()
            ripple.layer.fillColor = nil
            ripple.layer.isHidden = true
            root.addSublayer(ripple.layer)
            ripples.append(ripple)
        }
        for _ in 0..<3 {
            let bars = CAShapeLayer()
            bars.fillColor = nil
            bars.lineCap = .round
            root.addSublayer(bars)
            barLayers.append(bars)
        }

        root.addSublayer(replicator)
        orbiters = [
            Orbiter(band: 0, orbit: 0.25, direction: 1, baseSpeed: 0.20, speedGain: 1.5, hueOffset: 0.00,
                    startAngle: 0.0, shape: .circle, radius: 15),
            Orbiter(band: 1, orbit: 0.34, direction: -1, baseSpeed: 0.30, speedGain: 2.2, hueOffset: 0.30,
                    startAngle: 0.5, shape: .triangle, radius: 14),
            Orbiter(band: 2, orbit: 0.42, direction: 1, baseSpeed: 0.45, speedGain: 3.0, hueOffset: 0.58,
                    startAngle: 0.2, shape: .star(points: 4, inner: 0.4), radius: 12),
        ]
        for orbiter in orbiters {
            for ghost in orbiter.ghosts.reversed() {
                replicator.addSublayer(ghost)
            }
            replicator.addSublayer(orbiter.head)
        }

        core.shadowOffset = .zero
        core.shadowOpacity = 0.9
        root.addSublayer(core)
    }

    private var shapeLayers: [CAShapeLayer] {
        var all: [CAShapeLayer] = [core]
        all.append(contentsOf: barLayers)
        all.append(contentsOf: ripples.map { $0.layer })
        for orbiter in orbiters {
            all.append(orbiter.head)
            all.append(contentsOf: orbiter.ghosts)
        }
        return all
    }

    /// Call whenever the canvas size or screen scale changes.
    func resize(to newSize: CGSize, scale: CGFloat) {
        size = newSize
        centre = CGPoint(x: newSize.width / 2, y: newSize.height / 2)
        minSide = max(100, min(newSize.width, newSize.height))
        unit = minSide / 900

        root.frame = CGRect(origin: .zero, size: newSize)
        replicator.frame = root.bounds
        let copies = max(1, Config.audioSymmetry)
        replicator.instanceCount = copies
        replicator.instanceTransform = CATransform3DMakeRotation(2 * CGFloat.pi / CGFloat(copies), 0, 0, 1)

        core.position = centre
        for bars in barLayers { bars.position = centre }
        for ripple in ripples { ripple.layer.position = centre }
        for layer in shapeLayers { layer.contentsScale = scale }
    }

    /// Back to a calm, empty state (used when entering audio mode).
    func reset() {
        level = 0
        bass = 0
        mid = 0
        treble = 0
        presence = 0
        for i in spectrum.indices { spectrum[i] = 0 }
        lastOnsetCount = 0
        trailClock = 0
        for ripple in ripples {
            ripple.active = false
            ripple.layer.isHidden = true
        }
        for orbiter in orbiters {
            orbiter.history.removeAll()
            for ghost in orbiter.ghosts { ghost.isHidden = true }
        }
        update(dt: 0, signature: SoundSignature())
    }

    // MARK: - Per-frame update

    func update(dt: CGFloat, signature s: SoundSignature) {
        let attack = Config.audioAttack
        let release = Config.audioRelease
        time += dt

        // 1. Smooth the incoming signature so motion is fluid, not jittery.
        level = follow(level, CGFloat(s.level), dt: dt, attack: attack, release: release)
        bass = follow(bass, CGFloat(s.bass), dt: dt, attack: attack, release: release)
        mid = follow(mid, CGFloat(s.mid), dt: dt, attack: attack, release: release)
        treble = follow(treble, CGFloat(s.treble), dt: dt, attack: attack, release: release)
        centroid = follow(centroid, CGFloat(s.centroid), dt: dt, attack: 0.2, release: 0.4)
        for i in spectrum.indices {
            let target: CGFloat = i < s.spectrum.count ? CGFloat(s.spectrum[i]) : 0
            spectrum[i] = follow(spectrum[i], target, dt: dt, attack: attack, release: release * 0.8)
        }
        // `presence` is 1 while there is sound and eases to 0 in silence.
        presence = follow(presence, s.level > 0.05 ? 1 : 0, dt: dt, attack: 0.3, release: 1.8)
        let liveliness = 0.12 + 0.88 * presence

        // 2. Colour: slow drift + brightness of the sound; the blob follows the musical pitch.
        hueDrift += dt * (0.008 + 0.05 * level)
        hueDrift -= floor(hueDrift)
        let hue = hueDrift + 0.45 * centroid
        if s.pitchHz > 0 {
            let octaves = CGFloat(log2f(s.pitchHz / 261.63))
            var delta = (octaves - floor(octaves)) - pitchHue
            delta -= delta.rounded()
            pitchHue += delta * (1 - exp(-dt / 0.25))
        } else {
            pitchHue += dt * 0.01
        }
        pitchHue -= floor(pitchHue)

        root.opacity = Float(0.3 + 0.7 * presence)

        updateCore()
        updateBars(hue: hue, dt: dt, liveliness: liveliness)
        updateOrbiters(hue: hue, dt: dt, liveliness: liveliness)
        updateRipples(hue: hue, dt: dt, signature: s)
    }

    private func spectrumValue(at u: CGFloat) -> CGFloat {
        let x = clamp01(u) * CGFloat(spectrum.count - 1)
        let i = min(spectrum.count - 1, Int(x))
        let j = min(spectrum.count - 1, i + 1)
        let f = x - CGFloat(i)
        return spectrum[i] + (spectrum[j] - spectrum[i]) * f
    }

    private var ringRadius: CGFloat { minSide * (0.17 + 0.03 * bass) }

    private func updateCore() {
        let breathing = 1 + 0.06 * sin(time * 1.2)
        let radius = minSide * (0.04 + 0.055 * level + 0.035 * bass) * breathing
        let count = 96
        var points: [CGPoint] = []
        points.reserveCapacity(count)
        for m in 0..<count {
            let theta = CGFloat(m) / CGFloat(count) * 2 * CGFloat.pi
            // 0 at the bottom (bass) → 1 at the top (treble), mirrored left/right.
            var fromBottom = theta + CGFloat.pi / 2
            if fromBottom > CGFloat.pi { fromBottom -= 2 * CGFloat.pi }
            let u = abs(fromBottom) / CGFloat.pi
            let wobble = 0.45 * spectrumValue(at: u) * presence
                + 0.04 * sin(3 * theta + time * 1.3)
                + 0.03 * sin(5 * theta - time * 0.9)
            let r = radius * (1 + wobble)
            points.append(CGPoint(x: cos(theta) * r, y: sin(theta) * r))
        }
        // Smooth closed curve through the midpoints.
        let path = CGMutablePath()
        func midpoint(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
            CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
        }
        path.move(to: midpoint(points[count - 1], points[0]))
        for m in 0..<count {
            path.addQuadCurve(to: midpoint(points[m], points[(m + 1) % count]), control: points[m])
        }
        path.closeSubpath()

        let color = hsbColor(pitchHue, 0.9 - 0.35 * treble, 0.5 + 0.5 * level)
        core.path = path
        core.fillColor = color
        core.shadowColor = color
        core.shadowRadius = (10 + 45 * level) * unit
    }

    private func updateBars(hue: CGFloat, dt: CGFloat, liveliness: CGFloat) {
        barsAngle += dt * (0.04 + 0.55 * mid) * liveliness
        let inner = ringRadius
        let maxLength = minSide * 0.2
        let count = spectrum.count
        let groups = barLayers.count
        let bands = [bass, mid, treble]
        for (g, layer) in barLayers.enumerated() {
            let path = CGMutablePath()
            let from = count * g / groups
            let to = count * (g + 1) / groups
            for i in from..<to {
                let u = (CGFloat(i) + 0.5) / CGFloat(count)
                let length = 1.5 + maxLength * spectrum[i]
                let right = -CGFloat.pi / 2 + CGFloat.pi * u
                for angle in [right, CGFloat.pi - right] {
                    let dx = cos(angle)
                    let dy = sin(angle)
                    path.move(to: CGPoint(x: dx * inner, y: dy * inner))
                    path.addLine(to: CGPoint(x: dx * (inner + length), y: dy * (inner + length)))
                }
            }
            layer.path = path
            layer.lineWidth = max(2, minSide * 0.006)
            layer.strokeColor = hsbColor(hue + 0.12 * CGFloat(g), 0.8, 0.55 + 0.45 * bands[min(g, 2)])
            layer.setAffineTransform(CGAffineTransform(rotationAngle: barsAngle))
        }
    }

    private func updateOrbiters(hue: CGFloat, dt: CGFloat, liveliness: CGFloat) {
        let bands = [bass, mid, treble]
        trailClock += dt
        var record = false
        if trailClock >= AudioVisualizer.trailStep {
            record = true
            trailClock = min(trailClock - AudioVisualizer.trailStep, AudioVisualizer.trailStep)
        }
        let ghostCount = AudioVisualizer.trailGhosts
        let spacing = AudioVisualizer.trailSpacing

        for orbiter in orbiters {
            let energy = bands[orbiter.band]
            orbiter.angle += orbiter.direction * (orbiter.baseSpeed + orbiter.speedGain * energy) * liveliness * dt
            orbiter.rotation += orbiter.direction * (0.5 + 5 * energy) * liveliness * dt
            let radius = minSide * orbiter.orbit * (0.82 + 0.26 * energy + 0.04 * level)
            let position = CGPoint(x: centre.x + cos(orbiter.angle) * radius,
                                   y: centre.y + sin(orbiter.angle) * radius)
            let scale = unit * (0.45 + 1.9 * energy) * (0.6 + 0.4 * presence)
            let alpha = 0.3 + 0.7 * energy
            let color = hsbColor(hue + orbiter.hueOffset, 0.75, 0.7 + 0.3 * energy)

            orbiter.head.position = position
            orbiter.head.setAffineTransform(
                CGAffineTransform(rotationAngle: orbiter.rotation).scaledBy(x: scale, y: scale))
            orbiter.head.fillColor = color
            orbiter.head.opacity = Float(alpha)

            if record {
                orbiter.history.insert(
                    TrailSample(position: position, rotation: orbiter.rotation, scale: scale, alpha: alpha), at: 0)
                if orbiter.history.count > ghostCount * spacing {
                    orbiter.history.removeLast()
                }
            }
            for (j, ghost) in orbiter.ghosts.enumerated() {
                let index = (j + 1) * spacing - 1
                guard index < orbiter.history.count else {
                    ghost.isHidden = true
                    continue
                }
                let sample = orbiter.history[index]
                let age = CGFloat(j + 1) / CGFloat(ghostCount + 1)
                let ghostScale = sample.scale * (1 - 0.55 * age)
                ghost.isHidden = false
                ghost.position = sample.position
                ghost.setAffineTransform(
                    CGAffineTransform(rotationAngle: sample.rotation).scaledBy(x: ghostScale, y: ghostScale))
                ghost.fillColor = color
                ghost.opacity = Float(sample.alpha * pow(1 - age, 1.6) * 0.8)
            }
        }
    }

    private func updateRipples(hue: CGFloat, dt: CGFloat, signature s: SoundSignature) {
        if s.onsetCount != lastOnsetCount {
            lastOnsetCount = s.onsetCount
            // Reuse a free ripple, or the oldest one.
            let ripple = ripples.first(where: { !$0.active }) ?? ripples.max(by: { $0.age < $1.age })
            if let ripple = ripple {
                ripple.active = true
                ripple.age = 0
                ripple.strength = clamp01(CGFloat(s.onsetStrength))
                ripple.life = 1.0 + 0.8 * ripple.strength
                ripple.hue = hue + 0.5
            }
        }
        for ripple in ripples where ripple.active {
            ripple.age += dt
            let progress = ripple.age / ripple.life
            if progress >= 1 {
                ripple.active = false
                ripple.layer.isHidden = true
                continue
            }
            let eased = 1 - (1 - progress) * (1 - progress)
            let radius = ringRadius + minSide * (0.25 + 0.3 * ripple.strength) * eased
            ripple.layer.isHidden = false
            ripple.layer.path = CGPath(ellipseIn: CGRect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius),
                                       transform: nil)
            ripple.layer.lineWidth = (2 + 6 * ripple.strength) * (1 - 0.6 * progress) * unit
            ripple.layer.strokeColor = hsbColor(ripple.hue, 0.6, 1)
            ripple.layer.opacity = Float((1 - progress) * (1 - progress) * (0.35 + 0.65 * ripple.strength))
        }
    }
}
