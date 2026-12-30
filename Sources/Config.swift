import AppKit

// ─────────────────────────────────────────────────────────────────────────────
//  Config.swift — every easy-to-tweak setting lives here.
//  (Per-key shapes live in KeyMap.swift.)
// ─────────────────────────────────────────────────────────────────────────────

enum Config {

    // MARK: Canvas
    /// Background colour of the canvas (hex RGB). Black by default.
    static let background: RGB = 0x000000
    /// Soft neon glow around the key shapes. Set glowOpacity to 0 to turn it off.
    static let glowRadius: CGFloat = 18
    static let glowOpacity: Float = 0.85

    // MARK: Window
    /// false = open in a normal, resizable window. true = go straight to full screen.
    /// Full screen is switched on and off with Ctrl+Cmd+F or the green window button.
    static let startFullScreen = false
    /// Size of the window the first time the app opens (after that, macOS remembers it).
    static let windowSize = CGSize(width: 1100, height: 700)
    static let windowMinSize = CGSize(width: 480, height: 320)

    // MARK: Drawing
    /// true = the moving shape paints a permanent trail behind it.
    static let leaveTrace = true
    /// true  = printed ink never changes: new ink only lands where the canvas is still empty.
    /// false = new ink paints over old ink.
    static let printedInkStays = true
    /// Surprises on every key press. Set one to false to make that part fixed per key.
    static let randomColors = true
    static let randomShapes = true
    static let randomDirection = true
    /// true  = a new key wipes the canvas before it starts drawing (hold Shift to keep it).
    /// false = every new key draws on top of what is already there.
    static let clearOnNewKey = true
    /// Makes every key shape (and so its trail) bigger or smaller. 0.5 = half size.
    static let shapeScale: CGFloat = 1.0
    /// A window whose shorter side is smaller than this many points gets proportionally
    /// smaller, slower shapes, so a small window shows the same picture in miniature.
    /// Bigger windows and full screen use the sizes in KeyMap.swift as they are.
    static let fullSizeCanvas: CGFloat = 1200
    /// Light/dark bands along the trail so overlapping loops stay readable. 0 = flat colour.
    static let traceRipple: CGFloat = 0.22
    /// Option + key draws a "wireframe" trail: stamps this many points apart.
    static let wireframeSpacing: CGFloat = 16

    // MARK: Speed (Up / Down arrows)
    /// The speed steps the arrow keys move through, and where the app starts.
    static let speedSteps: [CGFloat] = [0.25, 0.35, 0.5, 0.7, 1, 1.4, 2, 2.8, 4]
    static let speedDefault: CGFloat = 1

    // MARK: Kaleidoscope (Left / Right arrows)
    /// The mirror counts the arrow keys move through (1 = off), and where the app starts.
    static let kaleidoscopeSteps: [Int] = [1, 2, 3, 4, 5, 6, 8, 10, 12]
    static let kaleidoscopeDefault = 1
    /// true = each slice is also mirrored, like a real kaleidoscope.
    static let kaleidoscopeMirror = true

    // MARK: Start screen ("Press any button" + keyboard guide)
    static let idleText = "Press any button"
    /// Seconds without a key press before the start screen comes back
    /// (only while nothing is drawing: blank canvas or paused).
    static let idleSeconds: Double = 5.0
    /// true = the start screen may also appear on top of a shape that is still drawing.
    static let idleOverlayWhileDrawing = false

    // MARK: Keys
    /// One Esc press stops whatever is running and shows the start screen.
    /// Two Esc presses within this many seconds leave full screen; in a window they quit the app.
    /// (Cmd+Q always quits.)
    static let escDoubleTapWindow: Double = 0.4
    /// true = Esc also wipes the canvas. false = the picture stays, dimmed behind the start screen.
    static let escWipesCanvas = false
    /// true = pressing Enter/Return a second time resumes a paused animation.
    static let enterResumes = true
    /// Stop the display from dimming/sleeping while the app is open.
    static let keepDisplayAwake = true

    // MARK: AI drawing (Cmd+I). Keys and day-to-day choices are in the Settings window (Cmd+,).
    /// Which AI is asked first until you choose otherwise in Settings. The other is the backup.
    static let aiFirst: AIProvider = .gemini
    /// Model names used until you type different ones in Settings.
    /// "gemini-flash-latest" is Google's name that always points at its current Flash model.
    static let aiGeminiModel = "gemini-flash-latest"
    static let aiOpenAIModel = "gpt-6.2-sol"
    /// Length of one AI piece in seconds, until you choose otherwise in Settings.
    static let aiPieceSeconds = 120
    /// The next piece is asked for this many seconds before the current one ends.
    static let aiLeadSeconds: Double = 15
    /// Longer side, in pixels, of the canvas picture sent to the AI.
    static let aiPictureSide: CGFloat = 512
    /// Seconds the AI's title and note stay on the canvas.
    static let aiNoteSeconds: Double = 14

    // MARK: Live Audio Mode (Space)
    /// FFT size is 2^audioFFTLog2 samples (11 → 2048).
    static let audioFFTLog2: Int = 11
    /// Number of bars in the circular spectrum.
    static let audioSpectrumBands = 40
    /// Mirror count of the orbiting shapes (kaleidoscope symmetry).
    static let audioSymmetry = 6
    /// Smoothing: how fast visuals rise to a louder sound / fall back, in seconds.
    static let audioAttack: CGFloat = 0.035
    static let audioRelease: CGFloat = 0.28
    /// Input below this RMS level (0…1) counts as silence.
    static let audioNoiseGate: Float = 0.003
    /// Quietest RMS level the auto-gain will stretch to "full". Lower = more sensitive.
    static let audioMinFullScale: Float = 0.02
    /// Seconds the auto-gain takes to adapt after a loud passage.
    static let audioAGCSeconds: Float = 8
    /// A sound must be this many times louder than the recent average to count as a peak.
    static let audioOnsetRatio: Float = 1.5
    /// Frequency band edges in Hz: bass | mid | treble.
    static let bassRange: ClosedRange<Float> = 30...250
    static let midRange: ClosedRange<Float> = 250...2000
    static let trebleRange: ClosedRange<Float> = 2000...12000
    /// Shown if the microphone cannot be used.
    static let micDeniedText = "Microphone is off — allow it in System Settings › Privacy & Security › Microphone"
    static let micMissingText = "No microphone found"
}

/// Hardware key codes for the reserved keys.
enum KeyCode {
    static let tab: UInt16 = 48
    static let delete: UInt16 = 51
    static let forwardDelete: UInt16 = 117
    static let left: UInt16 = 123
    static let right: UInt16 = 124
    static let down: UInt16 = 125
    static let up: UInt16 = 126
    static let escape: UInt16 = 53
    static let `return`: UInt16 = 36
    static let keypadEnter: UInt16 = 76
    static let space: UInt16 = 49
}
