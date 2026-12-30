import AppKit
import AVFoundation
import QuartzCore

// ─────────────────────────────────────────────────────────────────────────────
//  CanvasView.swift — the canvas that fills the window.
//  Owns the app's state (shape mode / audio mode / AI drawing / paused), handles
//  every key press and draws one frame per display refresh.
// ─────────────────────────────────────────────────────────────────────────────

final class CanvasView: NSView {

    enum Mode {
        case shapes     // normal keyboard mode
        case audio      // live microphone visualiser
    }

    /// One launched shape: how it looks, plus the motion that steers it.
    private struct ActiveShape {
        var preset: ShapePreset
        var path: CGPath
        var runner: MotionRunner    // position, direction and the motion "equation"
        var margin: CGFloat         // room the shape needs between its centre and the window edge
        var stride: CGFloat         // points between stamps for an unbroken trail
        var stampSpacing: CGFloat   // 0 = unbroken trail; otherwise points between stamps (wireframe)
        var elapsed: Double = 0
        var lastStampDistance: CGFloat = 0
        var lastStampTime: Double = 0
        var lastStampRotation: CGFloat = 0
        var lastStampScale: CGFloat = 1
    }

    private(set) var mode: Mode = .shapes
    private(set) var paused = false
    private var active: ActiveShape?
    private var isDrawing: Bool { active != nil && !paused }

    // Options changed with the arrow keys.
    private var speedIndex = Config.speedSteps.firstIndex(of: Config.speedDefault) ?? 0
    private var kaleidoscopeIndex = Config.kaleidoscopeSteps.firstIndex(of: Config.kaleidoscopeDefault) ?? 0
    private var speedFactor: CGFloat { Config.speedSteps[speedIndex] }
    private var kaleidoscope: Int { Config.kaleidoscopeSteps[kaleidoscopeIndex] }

    // Layers, back to front.
    private let visualizer = AudioVisualizer()
    private let trace = TraceCanvas()               // the printed picture
    private let mirror = CAReplicatorLayer()        // kaleidoscope copies of the moving shape: reflection
    private let rotor = CAReplicatorLayer()         // kaleidoscope copies of the moving shape: rotation
    private let shapeLayer = CAShapeLayer()         // the moving shape itself
    /// Where each kaleidoscope copy of a stamp goes (one entry = no kaleidoscope).
    private var copyTransforms: [CGAffineTransform] = [.identity]
    private let guide = GuideOverlay()
    private let toast = CATextLayer()
    private let caption = CATextLayer()             // the AI's title and note

    // AI drawing (Cmd+I).
    private let director = AIDirector()
    private var ownSettings: (speed: Int, kaleidoscope: Int)?   // your speed and kaleidoscope, put back when the AI stops
    var aiIsOn: Bool { director.isOn }
    /// The title of the piece the AI is drawing ("" when it is not drawing).
    var aiTitle: String { director.title }
    /// Called when AI drawing is asked for but no key has been saved yet.
    var needsAIKey: (() -> Void)?
    /// Called when AI drawing starts, stops or moves on to a new piece.
    var aiChanged: (() -> Void)?

    private let analyzer = AudioAnalyzer()

    private var lastKeyTime: CFTimeInterval = 0
    private var lastEscTime: CFTimeInterval = -100
    private var lastFrameTime: CFTimeInterval = 0
    private var lastFlushTime: CFTimeInterval = 0
    private var frameLink: AnyObject?
    private var frameTimer: Timer?
    private var watchdog: Timer?
    private var linkFrames = 0
    private var linkFramesAtLastCheck = 0
    private var stalledChecks = 0

    /// Space to keep clear at the top of the canvas (0 = none).
    var topInset: CGFloat = 0

    // MARK: - Setup

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)

        let rootLayer = CALayer()
        rootLayer.backgroundColor = Config.background.cgColor
        layer = rootLayer
        wantsLayer = true

        shapeLayer.fillRule = .evenOdd
        shapeLayer.lineJoin = .round
        shapeLayer.shadowOffset = .zero
        shapeLayer.shadowRadius = Config.glowRadius
        shapeLayer.shadowOpacity = Config.glowOpacity
        shapeLayer.isHidden = true

        toast.alignmentMode = .center
        toast.isWrapped = true                  // long messages run over two or three lines
        toast.opacity = 0
        toast.foregroundColor = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.92)
        toast.shadowOpacity = 1
        toast.shadowRadius = 6
        toast.shadowOffset = .zero

        rotor.addSublayer(shapeLayer)
        mirror.addSublayer(rotor)
        rootLayer.addSublayer(visualizer.root)
        rootLayer.addSublayer(trace.root)
        rootLayer.addSublayer(mirror)
        caption.alignmentMode = .left
        caption.isWrapped = false
        caption.truncationMode = .end
        caption.opacity = 0
        caption.foregroundColor = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.88)
        caption.shadowOpacity = 1
        caption.shadowRadius = 5
        caption.shadowOffset = .zero

        rootLayer.addSublayer(caption)
        rootLayer.addSublayer(guide.root)
        rootLayer.addSublayer(toast)

        director.beginPiece = { [weak self] plan in self?.beginPiece(plan) }
        director.play = { [weak self] step in self?.play(step) }
        director.say = { [weak self] text, seconds in self?.showToast(text, seconds: seconds) }
        director.picture = { [weak self] in self?.canvasPicture() }
        director.canvasSize = { [weak self] in self?.bounds.size ?? .zero }
        director.changed = { [weak self] in self?.aiChanged?() }

        lastKeyTime = CACurrentMediaTime()
        layoutLayers()
        showGuide()            // the start screen is visible from the first frame
    }

    required init?(coder: NSCoder) {
        fatalError("CanvasView is created in code only")
    }

    override var acceptsFirstResponder: Bool { true }
    override var isOpaque: Bool { true }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        layoutLayers()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        layoutLayers()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        layoutLayers()
        if window != nil {
            startFrames()
        } else {
            stopFrames()
        }
    }

    private func layoutLayers() {
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        mirror.frame = bounds
        rotor.frame = mirror.bounds
        applyKaleidoscope()
        shapeLayer.contentsScale = scale
        visualizer.resize(to: bounds.size, scale: scale)
        trace.resize(to: bounds.size, scale: scale)
        guide.layout(bounds: bounds, scale: scale)
        if guide.isVisible {
            guide.show(kaleidoscope: kaleidoscope, speed: speedFactor, keepColour: true)
        }
        let toastSize = max(16, bounds.width * 0.016)
        toast.contentsScale = scale
        toast.font = NSFont.systemFont(ofSize: toastSize, weight: .semibold)
        toast.fontSize = toastSize
        placeToast()
        let captionSize = max(13, min(20, bounds.width * 0.0125))
        caption.contentsScale = scale
        caption.font = NSFont.systemFont(ofSize: captionSize, weight: .medium)
        caption.fontSize = captionSize
        caption.frame = CGRect(x: captionSize * 1.2, y: captionSize * 0.9,
                               width: max(0, bounds.width - captionSize * 2.4), height: ceil(captionSize * 1.45))
        // The window changed size: a shape that is drawing bounces off the new edges from now on.
        if var shape = active {
            shape.runner.setArea(playArea(margin: shape.margin))
            active = shape
            drawShape()
        }
        CATransaction.commit()
    }

    // MARK: - Frame clock (locked to the display's refresh rate)

    private func startFrames() {
        guard frameLink == nil, frameTimer == nil else { return }
        lastFrameTime = CACurrentMediaTime()
        if #available(macOS 14.0, *) {
            // Fires once per screen refresh (60 Hz, or 120 Hz on ProMotion displays).
            let link = displayLink(target: self, selector: #selector(linkFired(_:)))
            let fps = Float(window?.screen?.maximumFramesPerSecond ?? 60)
            if fps > 60 {
                link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: fps, preferred: fps)
            }
            link.add(to: .main, forMode: .common)
            frameLink = link

            // Safety net: if the display link ever stops delivering frames while the
            // window is on screen, switch to a plain timer so the app never freezes.
            linkFrames = 0
            linkFramesAtLastCheck = 0
            stalledChecks = 0
            let timer = Timer(timeInterval: 1.0, target: self, selector: #selector(checkFrameLink(_:)),
                              userInfo: nil, repeats: true)
            RunLoop.main.add(timer, forMode: .common)
            watchdog = timer
        } else {
            startFrameTimer()
        }
    }

    /// Fallback frame clock for older macOS versions (and the safety net above).
    private func startFrameTimer() {
        guard frameTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 120.0, target: self, selector: #selector(frameFired(_:)),
                          userInfo: nil, repeats: true)
        RunLoop.main.add(timer, forMode: .common)
        frameTimer = timer
    }

    private func stopFrames() {
        if #available(macOS 14.0, *) {
            (frameLink as? CADisplayLink)?.invalidate()
        }
        frameLink = nil
        frameTimer?.invalidate()
        frameTimer = nil
        watchdog?.invalidate()
        watchdog = nil
    }

    @objc private func checkFrameLink(_ sender: Any) {
        let stalled = linkFrames == linkFramesAtLastCheck
        linkFramesAtLastCheck = linkFrames
        let onScreen = window?.occlusionState.contains(.visible) ?? false
        guard stalled, onScreen, NSApp.isActive else {
            stalledChecks = 0
            return
        }
        stalledChecks += 1
        if stalledChecks >= 2 {
            stopFrames()
            startFrameTimer()
        }
    }

    @objc private func linkFired(_ sender: Any) {
        linkFrames += 1
        frameFired(sender)
    }

    @objc private func frameFired(_ sender: Any) {
        let now = CACurrentMediaTime()
        let dt = max(0, min(now - lastFrameTime, 0.1))
        lastFrameTime = now
        advance(by: dt, now: now)
    }

    /// Moves everything forward by `dt` seconds.
    func advance(by dt: Double, now: CFTimeInterval) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        switch mode {
        case .shapes:
            if !paused {
                director.tick(dt)
            }
            if isDrawing {
                stepShape(dt, now: now)
            }
            // The start screen is suspended while the AI is drawing.
            if !guide.isVisible, !director.isOn, now - lastKeyTime >= Config.idleSeconds,
               !isDrawing || Config.idleOverlayWhileDrawing {
                showGuide()
            }
        case .audio:
            // The start screen is suspended in audio mode.
            if !paused {
                visualizer.update(dt: CGFloat(dt), signature: analyzer.snapshot())
            }
        }
        CATransaction.commit()
    }

    // MARK: - Keyboard

    func handle(_ event: NSEvent) {
        let plain = event.characters(byApplyingModifiers: []) ?? event.charactersIgnoringModifiers ?? ""
        handleKey(code: event.keyCode,
                  character: plain.lowercased(),
                  command: event.modifierFlags.contains(.command),
                  shift: event.modifierFlags.contains(.shift),
                  option: event.modifierFlags.contains(.option),
                  isRepeat: event.isARepeat,
                  now: CACurrentMediaTime())
    }

    func handleKey(code: UInt16, character: String, command: Bool, shift: Bool = false, option: Bool = false,
                   isRepeat: Bool, now: CFTimeInterval) {
        // Holding a key down must not spam the animation.
        if isRepeat { return }

        // Cmd shortcuts (Cmd+Q, Cmd+I, Cmd+, …) belong to the menu bar.
        if command { return }

        // In full screen the mouse pointer gets out of the way until the mouse moves.
        if window?.styleMask.contains(.fullScreen) == true {
            NSCursor.setHiddenUntilMouseMoves(true)
        }

        // Any key press counts as activity: hide the start screen and restart the idle timer.
        let guideWasVisible = guide.isVisible
        lastKeyTime = now
        guide.hide()

        switch code {
        case KeyCode.escape:
            if now - lastEscTime <= Config.escDoubleTapWindow {
                lastEscTime = -100
                if window?.styleMask.contains(.fullScreen) == true {
                    window?.toggleFullScreen(nil)       // Esc Esc in full screen: back to a window
                } else {
                    NSApp.terminate(nil)                // Esc Esc in a window: quit
                }
            } else {
                lastEscTime = now
                backToMenu()                            // one Esc: stop and show the start screen
            }

        case KeyCode.return, KeyCode.keypadEnter:
            togglePause()

        case KeyCode.space:
            if director.isOn { stopAI(announce: false) }
            if mode == .audio {
                leaveAudioMode()
            } else {
                enterAudioMode()
            }

        case KeyCode.tab:
            if !guideWasVisible { showGuide() }

        case KeyCode.delete, KeyCode.forwardDelete:
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            trace.clear()
            CATransaction.commit()

        case KeyCode.up:
            changeSpeed(by: 1)
        case KeyCode.down:
            changeSpeed(by: -1)
        case KeyCode.right:
            changeKaleidoscope(by: 1)
        case KeyCode.left:
            changeKaleidoscope(by: -1)

        default:
            // Shape keys are found by their position on the keyboard, not by their letter.
            guard let key = KeyMap.key(forCode: code) else { return }
            if mode == .audio {
                leaveAudioMode()
            }
            // Pressing a shape key while the AI is drawing takes over: the keys are yours again.
            let tookOver = director.isOn
            if tookOver { stopAI(announce: true) }
            launch(key, keepCanvas: shift || tookOver, wireframe: option)
        }
    }

    /// Esc: stops whatever is running (a shape, AI drawing or sound mode) and shows the
    /// start screen. The picture stays on the canvas unless Config.escWipesCanvas is true.
    private func backToMenu() {
        if director.isOn { stopAI(announce: false) }
        if mode == .audio { leaveAudioMode() }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        active = nil
        paused = false
        shapeLayer.isHidden = true
        if Config.escWipesCanvas { trace.clear() }
        CATransaction.commit()
        toast.removeAllAnimations()
        showGuide()
    }

    /// true while the start screen is showing. Only used by the developer check in SelfTest.swift.
    var menuIsShowing: Bool { guide.isVisible }
    /// true while a shape is moving. Only used by the developer check in SelfTest.swift.
    var shapeIsMoving: Bool { active != nil }

    private func togglePause() {
        if paused {
            if Config.enterResumes { paused = false }
        } else if mode == .audio || active != nil {
            paused = true
        }
    }

    // MARK: - Options (arrow keys)

    private func changeSpeed(by step: Int) {
        speedIndex = min(max(speedIndex + step, 0), Config.speedSteps.count - 1)
        let value = speedFactor
        let text = value == floor(value) ? String(format: "%.0f", Double(value)) : String(format: "%.2g", Double(value))
        showToast("Speed ×\(text)")
    }

    private func changeKaleidoscope(by step: Int) {
        kaleidoscopeIndex = min(max(kaleidoscopeIndex + step, 0), Config.kaleidoscopeSteps.count - 1)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        applyKaleidoscope()
        CATransaction.commit()
        showToast(kaleidoscope > 1 ? "Kaleidoscope \(kaleidoscope)" : "Kaleidoscope off")
    }

    /// Works out where the kaleidoscope copies go. Only ink printed from now on is
    /// affected; whatever is already on the canvas stays exactly as it is.
    private func applyKaleidoscope() {
        let slices = max(1, kaleidoscope)
        let mirrored = slices > 1 && Config.kaleidoscopeMirror
        let angle = 2 * CGFloat.pi / CGFloat(slices)

        // The moving shape is copied by the graphics card …
        rotor.instanceCount = slices
        rotor.instanceTransform = CATransform3DMakeRotation(angle, 0, 0, 1)
        mirror.instanceCount = mirrored ? 2 : 1
        mirror.instanceTransform = CATransform3DMakeScale(-1, 1, 1)

        // … and its printed trail is stamped once per copy, using the same geometry.
        let centre = CGPoint(x: bounds.midX, y: bounds.midY)
        var transforms: [CGAffineTransform] = []
        for flip in 0..<(mirrored ? 2 : 1) {
            for slice in 0..<slices {
                transforms.append(
                    CGAffineTransform(translationX: -centre.x, y: -centre.y)
                        .concatenating(CGAffineTransform(rotationAngle: angle * CGFloat(slice)))
                        .concatenating(CGAffineTransform(scaleX: flip == 1 ? -1 : 1, y: 1))
                        .concatenating(CGAffineTransform(translationX: centre.x, y: centre.y)))
            }
        }
        copyTransforms = transforms
    }

    // MARK: - Launching a shape

    /// A random palette: three related colours the shape drifts between.
    private func randomPalette() -> [RGB] {
        let hue = CGFloat.random(in: 0..<1)
        if Int.random(in: 0..<8) == 0 {
            return Palette.rainbow
        }
        let spreads: [CGFloat] = [0.06, 0.1, 0.16, 0.33, 0.5]
        let spread = spreads.randomElement() ?? 0.1
        return [RGB(hue: hue, saturation: 0.88, brightness: 1),
                RGB(hue: hue + spread, saturation: 0.8, brightness: 1),
                RGB(hue: hue - spread / 2, saturation: 0.5, brightness: 1)]
    }

    /// Starts the shape that belongs to a key.
    /// Fixed by the key: size and speed (row) and the motion (column).
    /// A surprise each time: start point, first direction, colour and shape.
    func launch(_ key: KeySpec, keepCanvas: Bool = false, wireframe: Bool = false) {
        let rowIndex = min(max(key.row, 0), KeyMap.rows.count - 1)
        let motion = key.motion ?? Motion.allCases.randomElement() ?? .straight
        // The "surprise" key picks a random version as well as a random motion.
        let variant = key.motion == nil ? Int.random(in: 0...3) : key.variant

        var look = ShapeLook(.circle)
        if !KeyMap.shapes.isEmpty {
            if Config.randomShapes {
                look = KeyMap.shapes.randomElement() ?? look
            } else {
                look = KeyMap.shapes[(motion.rawValue + KeyMap.shapes.count) % KeyMap.shapes.count]
            }
        }
        let colors = Config.randomColors ? randomPalette() : Palette.around(hue: key.x / 13.5 * 0.88)

        // First direction: anywhere round the compass, but never exactly along an edge.
        var degrees: CGFloat = 20 + 41 * CGFloat(max(0, key.column)) + 17 * CGFloat(key.row)
        if Config.randomDirection {
            degrees = CGFloat(Int.random(in: 0..<4)) * 90 + CGFloat.random(in: 12...78)
        }
        start(motion: motion, variant: variant, row: rowIndex, look: look, colors: colors,
              colorRate: Config.randomColors ? CGFloat.random(in: 0.2...0.6) : 0.4,
              keepCanvas: keepCanvas || !Config.clearOnNewKey, wireframe: wireframe,
              at: nil, degrees: degrees, clockwise: Config.randomDirection ? Bool.random() : false)
    }

    /// The rectangle a shape's centre may move in, given the room it needs at the edges.
    private func playArea(margin: CGFloat) -> CGRect {
        var area = CGRect(x: margin, y: margin,
                          width: bounds.width - 2 * margin,
                          height: bounds.height - topInset - 2 * margin)
        if area.width < 1 { area = CGRect(x: bounds.midX, y: area.minY, width: 0, height: area.height) }
        if area.height < 1 { area = CGRect(x: area.minX, y: bounds.midY, width: area.width, height: 0) }
        return area
    }

    /// Sets a shape moving. Used by the keys and by AI drawing.
    /// `at` is the start point as fractions of the canvas (nil = anywhere).
    private func start(motion: Motion, variant: Int, row rowIndex: Int, look chosen: ShapeLook, colors: [RGB],
                       colorRate: CGFloat, keepCanvas: Bool, wireframe: Bool, at unit: CGPoint?, degrees: CGFloat,
                       clockwise: Bool) {
        // The row's size, speed and pattern size, fitted to the window as it is right now.
        let row = KeyMap.rows[min(max(rowIndex, 0), KeyMap.rows.count - 1)].fitted(to: bounds.size)
        let look = row.dots ? ShapeLook(.circle) : chosen

        var preset = ShapePreset(shape: look.shape,
                                 size: row.size * Config.shapeScale,
                                 speed: row.speed,
                                 spin: look.spin,
                                 pulse: look.pulse,
                                 pulseRate: look.pulseRate,
                                 colors: colors,
                                 colorRate: colorRate,
                                 style: .solid,
                                 facesTravel: look.facesTravel)
        let size = preset.size
        paused = false

        // Option + key: a "wireframe" trail. Shapes become outlines stamped a little apart;
        // dots stay dots and become a dotted line.
        var spacing: CGFloat = 0
        if wireframe {
            if !row.dots {
                preset.style = .outline(max(2, size * 0.1))
                spacing = max(Config.wireframeSpacing, size * 0.25)
            } else {
                spacing = max(Config.wireframeSpacing, size * 3.5)
            }
        }

        // Space the shape needs around its centre at its largest size.
        let margin = size * (1 + abs(preset.pulse)) * 1.05 + preset.style.lineWidth + 6
        let area = playArea(margin: margin)

        var origin = CGPoint(x: area.width > 0 ? CGFloat.random(in: area.minX...area.maxX) : area.minX,
                             y: area.height > 0 ? CGFloat.random(in: area.minY...area.maxY) : area.minY)
        if let unit = unit {
            origin = CGPoint(x: area.minX + clamp01(unit.x) * area.width, y: area.minY + clamp01(unit.y) * area.height)
        }
        let runner = MotionRunner(motion: motion,
                                  variant: variant,
                                  start: origin,
                                  heading: degrees * CGFloat.pi / 180,
                                  area: area,
                                  reach: row.reach,
                                  gap: max(14, size * 2.3),
                                  clockwise: clockwise,
                                  seed: UInt64.random(in: UInt64.min...UInt64.max))

        // Bigger shapes can be stamped further apart without the trail looking bumpy.
        let stride = min(10, max(1, sqrt(1.2 * size)))
        var shape = ActiveShape(preset: preset,
                                path: preset.shape.path(radius: size),
                                runner: runner,
                                margin: margin,
                                stride: stride,
                                stampSpacing: spacing)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if !keepCanvas { trace.clear() }
        shapeLayer.path = shape.path
        switch preset.style {
        case .solid:
            shapeLayer.lineWidth = 0
            shapeLayer.strokeColor = nil
        case .outline(let width):
            shapeLayer.lineWidth = width
            shapeLayer.fillColor = nil
        }
        shapeLayer.isHidden = false
        stampShape(&shape, force: true)
        active = shape
        trace.flush()
        drawShape()
        CATransaction.commit()
    }

    /// Runs the shape forward by `dt` seconds, printing the trail as it goes.
    private func stepShape(_ dt: Double, now: CFTimeInterval) {
        guard var shape = active else { return }

        // The motion is cut into small steps so curves stay smooth and the trail has no gaps.
        let time = dt * Double(speedFactor)
        let speed = max(0, shape.preset.speed)
        let travel = speed * CGFloat(time)
        let longest = min(shape.stride, 2.5)
        let steps = min(800, max(1, Int((travel / longest).rounded(.up))))
        let stepDistance = travel / CGFloat(steps)
        let stepTime = time / Double(steps)
        for _ in 0..<steps {
            shape.runner.advance(by: stepDistance)
            shape.elapsed += stepTime
            stampShape(&shape)
        }
        active = shape

        // Showing new trail pixels 60 times a second is plenty; the shape itself moves every frame.
        if now - lastFlushTime >= 1.0 / 65.0 {
            lastFlushTime = now
            trace.flush()
        }
        drawShape()
    }

    /// Rotation, size and colour of the shape at its current moment.
    private func look(of shape: ActiveShape) -> (rotation: CGFloat, scale: CGFloat, color: RGB) {
        let preset = shape.preset
        let t = CGFloat(shape.elapsed)
        let facing = preset.facesTravel ? shape.runner.heading - CGFloat.pi / 2 : 0
        let rotation = facing + preset.spin * CGFloat.pi / 180 * t
        let scale = max(0.05, 1 + preset.pulse * sin(2 * CGFloat.pi * preset.pulseRate * t))
        let color = RGB.blend(preset.colors, at: preset.colorRate * t)
        return (rotation, scale, color)
    }

    /// Prints the shape, as it looks right now, into the permanent picture.
    private func stampShape(_ shape: inout ActiveShape, force: Bool = false) {
        guard Config.leaveTrace else { return }
        let look = look(of: shape)
        let moved = shape.runner.distance - shape.lastStampDistance

        if !force {
            if shape.stampSpacing > 0 {
                // Wireframe trails are stamped a little apart so each outline stays visible.
                if moved < shape.stampSpacing, shape.elapsed - shape.lastStampTime < 0.25 { return }
            } else {
                // Unbroken trail: print again once the shape has moved, turned or grown enough.
                let turned = abs(look.rotation - shape.lastStampRotation) >= 4 * CGFloat.pi / 180
                let resized = abs(look.scale - shape.lastStampScale) >= 0.025
                if moved < shape.stride, !turned, !resized { return }
            }
        }
        shape.lastStampDistance = shape.runner.distance
        shape.lastStampTime = shape.elapsed
        shape.lastStampRotation = look.rotation
        shape.lastStampScale = look.scale

        var color = look.color
        if Config.traceRipple > 0, shape.preset.size >= 12 {
            // Gentle light/dark bands along the trail (skipped for dots, which draw clean lines).
            let length = min(60, max(18, shape.preset.size * 0.7))
            let wave = 0.5 - 0.5 * cos(2 * CGFloat.pi * shape.runner.distance / length)
            color = color.scaled(1 - Config.traceRipple * wave)
        }
        let ink = color.cgColor
        let placed = CGAffineTransform(translationX: shape.runner.position.x, y: shape.runner.position.y)
            .rotated(by: look.rotation)
            .scaledBy(x: look.scale, y: look.scale)
        for copy in copyTransforms {
            trace.stamp(path: shape.path, transform: placed.concatenating(copy), color: ink,
                        style: shape.preset.style, under: Config.printedInkStays)
        }
    }

    /// Places the glowing moving shape on top of the picture.
    private func drawShape() {
        guard let shape = active else { return }
        let look = look(of: shape)
        shapeLayer.position = shape.runner.position
        shapeLayer.setAffineTransform(
            CGAffineTransform(rotationAngle: look.rotation).scaledBy(x: look.scale, y: look.scale))
        let color = look.color.cgColor
        switch shape.preset.style {
        case .solid:
            shapeLayer.fillColor = color
        case .outline:
            shapeLayer.strokeColor = color
        }
        shapeLayer.shadowColor = color
    }

    private func clearShape() {
        active = nil
        paused = false
        shapeLayer.isHidden = true
        trace.clear()
    }

    // MARK: - AI drawing (Cmd+I)

    /// Starts or stops AI drawing.
    func toggleAI() {
        if director.isOn {
            stopAI(announce: true)
            return
        }
        guard !AppSettings.shared.order.isEmpty else {
            needsAIKey?()               // no key saved yet: the Settings window opens
            return
        }
        if mode == .audio {
            leaveAudioMode()
        }
        guide.hide()
        paused = false
        lastKeyTime = CACurrentMediaTime()
        ownSettings = (speedIndex, kaleidoscopeIndex)
        director.start()
    }

    private func stopAI(announce: Bool) {
        guard director.isOn else { return }
        director.stop()
        caption.removeAllAnimations()
        caption.opacity = 0
        lastKeyTime = CACurrentMediaTime()
        // The AI changed the speed and kaleidoscope for its own pieces: put yours back.
        if let own = ownSettings {
            ownSettings = nil
            speedIndex = own.speed
            if kaleidoscopeIndex != own.kaleidoscope {
                kaleidoscopeIndex = own.kaleidoscope
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                applyKaleidoscope()
                CATransaction.commit()
            }
        }
        if announce {
            showToast("AI drawing stopped. The keys are yours.", seconds: 2.5)
        }
    }

    /// A new AI piece begins: wipe if it asked for a clean canvas, and show its title and note.
    private func beginPiece(_ plan: AIDirector.Plan) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if plan.wipe { trace.clear() }
        CATransaction.commit()
        guard plan.by != "Autopilot" else { return }
        toast.removeAllAnimations()             // the "Asking…" message has done its job
        guard AppSettings.shared.showNotes else { return }
        let text = "\(plan.by)  ·  \(plan.title)" + (plan.note.isEmpty ? "" : "  —  \(plan.note)")
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        caption.string = text
        caption.opacity = 0
        CATransaction.commit()
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0.0, 1.0, 1.0, 0.0]
        fade.keyTimes = [0, 0.05, 0.85, 1]
        fade.duration = Config.aiNoteSeconds
        caption.add(fade, forKey: "fade")
    }

    /// Plays one step of an AI piece: the same thing a key press does, with the AI's choices.
    private func play(_ step: AIDirector.Step) {
        if let index = Config.speedSteps.indices.min(by: {
            abs(Config.speedSteps[$0] - step.speed) < abs(Config.speedSteps[$1] - step.speed) }) {
            speedIndex = index
        }
        if let index = Config.kaleidoscopeSteps.firstIndex(of: step.kaleidoscope), index != kaleidoscopeIndex {
            kaleidoscopeIndex = index
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            applyKaleidoscope()
            CATransaction.commit()
        }
        let look = step.look ?? KeyMap.shapes.randomElement() ?? ShapeLook(.circle)
        let degrees = step.heading ?? CGFloat(Int.random(in: 0..<4)) * 90 + CGFloat.random(in: 12...78)
        start(motion: step.motion, variant: step.variant ?? step.row, row: step.row, look: look,
              colors: step.colors.isEmpty ? randomPalette() : step.colors, colorRate: 0.25,
              keepCanvas: true, wireframe: step.wireframe,
              at: step.start, degrees: degrees, clockwise: Bool.random())
    }

    /// A small JPEG of the picture so far, for the AI to look at. nil while the canvas is empty.
    private func canvasPicture() -> Data? {
        guard !trace.isEmpty else { return nil }
        trace.flush()
        guard let image = trace.snapshot(maxSide: Config.aiPictureSide, background: Config.background.cgColor) else { return nil }
        return NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.6])
    }

    // MARK: - Start screen and messages

    private func showGuide() {
        guide.show(kaleidoscope: kaleidoscope, speed: speedFactor)
    }

    /// A short message at the bottom of the screen that fades away by itself.
    /// Sizes the message box to its text: one line for short messages, more for long ones.
    private func placeToast() {
        let size = toast.fontSize
        let width = bounds.width * 0.86
        var height = ceil(size * 1.4)
        if let text = toast.string as? String, !text.isEmpty {
            let font = NSFont.systemFont(ofSize: size, weight: .semibold)
            let box = NSAttributedString(string: text, attributes: [.font: font]).boundingRect(
                with: CGSize(width: width - 4, height: 10_000), options: [.usesLineFragmentOrigin, .usesFontLeading])
            height = max(height, ceil(box.height) + ceil(size * 0.4))
        }
        toast.frame = CGRect(x: (bounds.width - width) / 2, y: bounds.height * 0.07, width: width, height: height)
    }

    private func showToast(_ text: String, seconds: Double = 1.6) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        toast.string = text
        toast.opacity = 0
        placeToast()
        CATransaction.commit()

        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [1.0, 1.0, 0.0]
        fade.keyTimes = [0, 0.75, 1]
        fade.duration = seconds
        toast.add(fade, forKey: "fade")
    }

    // MARK: - Live Audio Mode

    private func enterAudioMode() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        clearShape()
        mode = .audio
        visualizer.reset()
        visualizer.root.isHidden = false
        CATransaction.commit()

        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            startListening()
        case .notDetermined:
            // First use: macOS shows its permission prompt.
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                DispatchQueue.main.async { [weak self] in
                    self?.microphoneAnswered(granted)
                }
            }
        default:
            leaveAudioMode()
            showToast(Config.micDeniedText, seconds: 8)
        }
    }

    private func microphoneAnswered(_ granted: Bool) {
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        guard mode == .audio else { return }
        if granted {
            startListening()
        } else {
            leaveAudioMode()
            showToast(Config.micDeniedText, seconds: 8)
        }
    }

    private func startListening() {
        do {
            try analyzer.start()
        } catch {
            leaveAudioMode()
            showToast(Config.micMissingText, seconds: 6)
        }
    }

    private func leaveAudioMode() {
        analyzer.stop()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        visualizer.root.isHidden = true
        CATransaction.commit()
        mode = .shapes
        paused = false
        lastKeyTime = CACurrentMediaTime()
    }

    /// A picture of the canvas as PNG data. Only used by the developer check in SelfTest.swift.
    func debugPNG() -> Data? {
        let width = max(1, Int(bounds.width))
        let height = max(1, Int(bounds.height))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
              let root = layer
        else { return nil }
        trace.flush()
        root.render(in: ctx)
        guard let image = ctx.makeImage() else { return nil }
        return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }

    /// Called when the app quits.
    func shutDown() {
        director.stop()
        analyzer.stop()
        stopFrames()
    }
}
