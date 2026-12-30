import AppKit

// ─────────────────────────────────────────────────────────────────────────────
//  AIDirector.swift — AI drawing (Cmd+I).
//
//  The AI does not draw pixels. It is told how the canvas works and replies with
//  a short "piece": a title, a one-line note, and a handful of steps. Each step
//  says which motion to run, how big, what shape and colours, for how long, and
//  the kaleidoscope and speed to use. The app plays the steps; when a piece is
//  nearly over it asks for the next one, sending a small picture of the canvas
//  so the AI can see what it has made so far.
//
//  The AI only chooses from what the keyboard can already do, so it can never
//  break the rules of the canvas (printed ink still never changes).
// ─────────────────────────────────────────────────────────────────────────────

final class AIDirector {

    /// One instruction: "run this motion with this look for this long".
    struct Step {
        var motion: Motion
        var variant: Int?               // 0…3: which version of the motion; nil = the one that goes with the size
        var row: Int                    // 0 dots … 3 big (the keyboard rows)
        var look: ShapeLook?            // nil = surprise
        var colors: [RGB]               // empty = surprise
        var seconds: Double
        var kaleidoscope: Int
        var speed: CGFloat
        var wireframe: Bool
        var start: CGPoint?             // 0…1 across and up the canvas; nil = surprise
        var heading: CGFloat?           // degrees, 0 = right, 90 = up; nil = surprise
    }

    struct Plan {
        var title: String
        var note: String
        var wipe: Bool                  // true = start on a clean canvas
        var steps: [Step]
        var by: String                  // who composed it, for the caption
    }

    // The canvas plugs itself in here.
    var beginPiece: ((Plan) -> Void)?
    var play: ((Step) -> Void)?
    var say: ((String, Double) -> Void)?
    var picture: (() -> Data?)?
    var canvasSize: (() -> CGSize)?
    var changed: (() -> Void)?

    private(set) var isOn = false
    /// The title of the piece being drawn, for the window title.
    private(set) var title = ""

    private var current: Plan?
    private var stepIndex = 0
    private var stepLeft: Double = 0
    private var next: Plan?
    private var asking = false
    private var generation = 0          // goes up on every start/stop, so late answers are ignored
    private var recentTitles: [String] = []
    private var lastProblem = ""

    // MARK: - On / off

    func start() {
        guard !isOn else { return }
        isOn = true
        generation += 1
        current = nil
        next = nil
        asking = false
        lastProblem = ""
        title = ""
        let first = AppSettings.shared.order.first?.label ?? "the AI"
        say?("Asking \(first) what to draw…", 8)
        ask()
        changed?()
    }

    func stop() {
        guard isOn else { return }
        isOn = false
        generation += 1
        current = nil
        next = nil
        asking = false
        title = ""
        changed?()
    }

    // MARK: - Playing a piece

    /// Called once per frame while the canvas is not paused.
    func tick(_ dt: Double) {
        guard isOn else { return }
        guard let plan = current else {
            if let ready = next {
                next = nil
                begin(ready)
            }
            return
        }
        stepLeft -= dt
        if stepLeft <= 0 {
            if stepIndex + 1 < plan.steps.count {
                stepIndex += 1
                startStep()
            } else if let ready = next {
                next = nil
                begin(ready)
            } else if !asking {
                ask()
            }
            // Otherwise the last shape simply keeps drawing until the next piece arrives.
        } else if !asking, next == nil, timeLeft(in: plan) <= Config.aiLeadSeconds {
            ask()           // ask a little early, so there is no pause between pieces
        }
    }

    private func timeLeft(in plan: Plan) -> Double {
        var total = max(0, stepLeft)
        for step in plan.steps.dropFirst(stepIndex + 1) { total += step.seconds }
        return total
    }

    private func begin(_ plan: Plan) {
        current = plan
        stepIndex = 0
        title = plan.title
        recentTitles.append(plan.title)
        if recentTitles.count > 5 { recentTitles.removeFirst() }
        beginPiece?(plan)
        startStep()
        changed?()
    }

    private func startStep() {
        guard let plan = current, stepIndex < plan.steps.count else { return }
        let step = plan.steps[stepIndex]
        stepLeft = step.seconds
        play?(step)
    }

    // MARK: - Asking the AI

    private func ask() {
        let settings = AppSettings.shared
        let order = settings.order
        let seconds = settings.pieceSeconds
        guard !order.isEmpty else {
            next = AIDirector.autopilot(seconds: seconds)
            return
        }
        asking = true
        let mine = generation
        let jpeg = settings.sendPicture ? picture?() : nil
        let size = canvasSize?() ?? CGSize(width: 1200, height: 800)
        let system = AIDirector.instructions(seconds: seconds)
        let user = AIDirector.request(size: size, hasInk: jpeg != nil, seconds: seconds,
                                      recent: recentTitles, direction: settings.direction)
        let keys = order.map { ($0, settings.key($0), settings.model($0)) }

        Task {
            var plan: Plan?
            var problems: [String] = []
            for (provider, key, model) in keys {
                let answer = await AIClient.ask(provider, key: key, model: model, system: system, user: user, jpeg: jpeg)
                if answer.ok, let parsed = AIDirector.parse(answer.text, by: provider.label) {
                    plan = parsed
                    break
                }
                problems.append(answer.ok ? "\(provider.label) answered, but not with a plan the canvas can play." : answer.error)
            }
            let result = plan
            let trouble = problems.joined(separator: " ")
            DispatchQueue.main.async { [weak self] in
                self?.answered(mine, result, trouble, seconds)
            }
        }
    }

    private func answered(_ mine: Int, _ plan: Plan?, _ trouble: String, _ seconds: Int) {
        guard mine == generation, isOn else { return }
        asking = false
        if let plan = plan {
            next = plan
            lastProblem = ""
        } else {
            // Keep the picture going with a piece made up on the spot, and try the AI again next time.
            if trouble != lastProblem {
                say?("AI not available. \(trouble) Drawing on autopilot for now.", 10)
            }
            lastProblem = trouble
            next = AIDirector.autopilot(seconds: seconds)
        }
    }

    // MARK: - What the AI is told

    static let sizeNames = ["dots", "small", "medium", "big"]

    /// Shape names the AI may use, and the look each one gets.
    static let shapeLooks: [(String, ShapeLook)] = [
        ("circle", ShapeLook(.circle)),
        ("triangle", ShapeLook(.triangle, spin: 120)),
        ("square", ShapeLook(.square, spin: -90)),
        ("pentagon", ShapeLook(.pentagon, spin: 100)),
        ("hexagon", ShapeLook(.hexagon, pulse: 0.2, pulseRate: 2)),
        ("star", ShapeLook(.star(points: 5, inner: 0.45), spin: 180)),
        ("diamond", ShapeLook(.diamond, spin: -150)),
        ("cross", ShapeLook(.cross, spin: 220)),
        ("heart", ShapeLook(.heart, pulse: 0.2, pulseRate: 2.4, facesTravel: true)),
        ("flower", ShapeLook(.flower(petals: 6), spin: 90)),
        ("ring", ShapeLook(.ring(thickness: 0.3), pulse: 0.3, pulseRate: 1.2)),
        ("gear", ShapeLook(.gear(teeth: 9), spin: -200)),
        ("drop", ShapeLook(.drop, facesTravel: true)),
        ("arrow", ShapeLook(.arrow, facesTravel: true)),
    ]

    static func instructions(seconds: Int) -> String {
        let motions = Motion.allCases.map { $0.name }.joined(separator: ", ")
        let shapes = shapeLooks.map { $0.0 }.joined(separator: ", ")
        let mirrors = Config.kaleidoscopeSteps.map { String($0) }.joined(separator: ", ")
        let versions = Motion.allCases.map { motion in
            "  \(motion.name): " + motion.versions.enumerated().map { "\($0.offset + 1) \($0.element)" }.joined(separator: "; ")
        }.joined(separator: "\n")
        return [
            "You are the artist behind KeyCanvas, a generative drawing instrument with a black canvas. You do not draw pixels. You direct one moving shape that prints a permanent trail, by choosing its motion, size, shape, colours, how long it runs, and the kaleidoscope and speed settings. Someone is watching the picture build up live, so make it worth watching.",
            "How the instrument behaves:",
            "- One shape moves at a time. It bounces off the canvas edges and keeps drawing for the seconds you give it.",
            "- Printed ink is permanent. New ink never covers old ink; it only fills canvas that is still black. So draw fine detail and the foreground FIRST, and broad fills and backgrounds LAST. A canvas that is nearly full cannot take more: wipe it and start a new piece.",
            "- Sizes: dots = a thin, very fast line (always a dot); small = a fast ribbon; medium = a slower, thick band; big = a slow, very wide band that covers area quickly. Use big sparingly and briefly, or it floods the canvas.",
            "- Motions: \(motions). Each motion has four versions, numbered 1 to 4:",
            versions,
            "  Spirals, stars, flowers and similar figures are drawn one after another at fresh spots. Orbit versions circle the canvas centre.",
            "- Shapes (ignored for dots): \(shapes).",
            "- Kaleidoscope: \(mirrors). 1 is off; other values repeat new ink as that many mirrored slices around the canvas centre. It affects new ink only.",
            "- Speed: 0.25 to 4, where 1 is normal.",
            "- wireframe true prints separate outlines along the path instead of a solid band.",
            "- colors: 1 to 3 hex colours; the trail drifts between them. Bright, saturated colours read best on black.",
            "- version: 1 to 4, which version of the motion to draw (see the list above). Any version works with any size.",
            "- x and y: where the shape starts, as fractions of the canvas from the left edge and from the bottom edge (0 to 1). heading: its first direction in degrees (0 = right, 90 = up). Leave them out for a surprise.",
            "Your task: compose the next piece as 3 to 7 steps lasting about \(seconds) seconds in total, each step 4 to 45 seconds. Have one clear idea and commit to it: a mood, a palette, a structure. Contrast matters: thin against thick, fast against slow, symmetry against a single loose line. Do not repeat the approach of your recent pieces.",
            "If a picture of the canvas is attached, look at it. Decide whether to build on it (wipe false) or start fresh (wipe true), and let the note say in plain words what you see or what you are about to do. With no picture, the canvas is empty.",
            "Reply with one JSON object only, no markdown, in exactly this shape:",
            "{\"title\": \"a name for this piece, at most 5 words\", \"note\": \"one sentence, at most 18 words\", \"wipe\": false, \"steps\": [{\"motion\": \"spiral\", \"version\": 2, \"size\": \"dots\", \"shape\": \"circle\", \"colors\": [\"#00E5FF\", \"#7C4DFF\"], \"seconds\": 14, \"kaleidoscope\": 6, \"speed\": 1.4, \"wireframe\": false, \"x\": 0.5, \"y\": 0.5, \"heading\": 45}]}",
        ].joined(separator: "\n")
    }

    static func request(size: CGSize, hasInk: Bool, seconds: Int, recent: [String], direction: String) -> String {
        let clock = DateFormatter()
        clock.dateFormat = "HH:mm"
        var facts: [String: Any] = [
            "canvas": ["widthPoints": Int(size.width), "heightPoints": Int(size.height),
                       "state": hasInk ? "has ink; the attached picture shows it" : "empty"],
            "secondsToFill": seconds,
            "yourRecentPieces": recent,
            "timeOfDay": clock.string(from: Date()),
        ]
        let wish = direction.trimmingCharacters(in: .whitespacesAndNewlines)
        if !wish.isEmpty {
            facts["directionFromTheViewer"] = wish
        }
        let data = (try? JSONSerialization.data(withJSONObject: facts, options: [.sortedKeys])) ?? Data()
        return "Compose the next piece.\n" + (String(data: data, encoding: .utf8) ?? "{}")
    }

    // MARK: - Reading the AI's answer

    private static func number(_ value: Any?) -> Double? {
        if let n = value as? NSNumber, !(value is Bool) { return n.doubleValue }
        if let s = value as? String { return Double(s.trimmingCharacters(in: .whitespaces)) }
        return nil
    }

    private static func colour(_ value: Any?) -> RGB? {
        guard var text = value as? String else { return nil }
        text = text.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("#") { text.removeFirst() }
        if text.count == 3 { text = text.map { "\($0)\($0)" }.joined() }
        guard text.count == 6, let hex = UInt32(text, radix: 16) else { return nil }
        var rgb = RGB(hex)
        // Nearly black ink would be invisible on the black canvas: lift it.
        let brightest = max(rgb.r, rgb.g, rgb.b)
        if brightest < 0.35 {
            let lift = brightest > 0.02 ? 0.35 / brightest : 0
            rgb = lift > 0 ? RGB(r: rgb.r * lift, g: rgb.g * lift, b: rgb.b * lift) : RGB(r: 0.35, g: 0.35, b: 0.4)
        }
        return rgb
    }

    private static func clip(_ value: Any?, _ limit: Int) -> String {
        let text = (value as? String ?? "").replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        return text.count > limit ? String(text.prefix(limit - 1)).trimmingCharacters(in: .whitespaces) + "…" : text
    }

    /// Finds the JSON in whatever the AI returned and turns it into a piece the canvas can play.
    /// Anything out of range is pulled back into range; anything unknown becomes a surprise.
    static func parse(_ text: String, by: String) -> Plan? {
        let cleaned = text.replacingOccurrences(of: "```json", with: "").replacingOccurrences(of: "```", with: "")
        guard let open = cleaned.firstIndex(of: "{"), let close = cleaned.lastIndex(of: "}"), open < close,
              let data = String(cleaned[open...close]).data(using: .utf8),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let rawSteps = root["steps"] as? [[String: Any]]
        else { return nil }

        var steps: [Step] = []
        for raw in rawSteps.prefix(10) {
            let motionName = (raw["motion"] as? String ?? "").lowercased()
            let motion = Motion.allCases.first { $0.name == motionName } ?? Motion.allCases.randomElement() ?? .scribble
            let sizeName = (raw["size"] as? String ?? "").lowercased()
            let row = sizeNames.firstIndex(of: sizeName) ?? Int.random(in: 0...2)
            let shapeName = (raw["shape"] as? String ?? "").lowercased()
            let look = shapeLooks.first { $0.0 == shapeName }?.1
            var colors: [RGB] = []
            for entry in (raw["colors"] as? [Any] ?? []).prefix(3) {
                if let rgb = colour(entry) { colors.append(rgb) }
            }
            if colors.isEmpty, let single = colour(raw["color"]) { colors = [single] }
            let seconds = min(60, max(3, number(raw["seconds"]) ?? 12))
            let wanted = Int((number(raw["kaleidoscope"]) ?? 1).rounded())
            let kaleidoscope = Config.kaleidoscopeSteps.min { abs($0 - wanted) < abs($1 - wanted) } ?? 1
            let speed = CGFloat(min(4, max(0.25, number(raw["speed"]) ?? 1)))
            var start: CGPoint?
            if let x = number(raw["x"]), let y = number(raw["y"]) {
                start = CGPoint(x: min(1, max(0, x)), y: min(1, max(0, y)))
            }
            let heading = number(raw["heading"]).map { CGFloat($0) }
            var variant: Int?
            if let wanted = number(raw["version"]) {
                variant = min(3, max(0, Int(wanted.rounded()) - 1))
            }
            steps.append(Step(motion: motion, variant: variant, row: row, look: look, colors: colors, seconds: seconds,
                              kaleidoscope: kaleidoscope, speed: speed, wireframe: raw["wireframe"] as? Bool ?? false,
                              start: start, heading: heading))
        }
        guard !steps.isEmpty else { return nil }
        let title = clip(root["title"], 48)
        return Plan(title: title.isEmpty ? "Untitled" : title, note: clip(root["note"], 150),
                    wipe: root["wipe"] as? Bool ?? false, steps: steps, by: by)
    }

    // MARK: - Autopilot (used only while the AI cannot be reached)

    static func autopilot(seconds: Int) -> Plan {
        let count = Int.random(in: 3...5)
        let hue = CGFloat.random(in: 0..<1)
        let mirrors = [1, 1, 3, 4, 6, 8].randomElement() ?? 1
        var steps: [Step] = []
        for index in 0..<count {
            let row = index == count - 1 ? Int.random(in: 1...2) : Int.random(in: 0...1)
            let shift = CGFloat(index) * 0.08
            steps.append(Step(motion: Motion.allCases.randomElement() ?? .spiral, variant: Int.random(in: 0...3),
                              row: row, look: nil,
                              colors: [RGB(hue: hue + shift, saturation: 0.85, brightness: 1),
                                       RGB(hue: hue + shift + 0.12, saturation: 0.7, brightness: 1)],
                              seconds: Double(seconds) / Double(count),
                              kaleidoscope: mirrors, speed: [0.7, 1, 1, 1.4].randomElement() ?? 1,
                              wireframe: Int.random(in: 0..<5) == 0, start: nil, heading: nil))
        }
        return Plan(title: "Autopilot", note: "", wipe: true, steps: steps, by: "Autopilot")
    }
}

// Only ever used on the main thread; this tells the compiler so.
extension AIDirector: @unchecked Sendable {}
