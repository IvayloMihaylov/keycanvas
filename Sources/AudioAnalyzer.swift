import AVFoundation
import Accelerate

// ─────────────────────────────────────────────────────────────────────────────
//  AudioAnalyzer.swift — microphone capture (AVAudioEngine) + FFT (vDSP).
//  Produces a small "sound signature" that the visualiser reads once per frame.
// ─────────────────────────────────────────────────────────────────────────────

/// Everything is normalised to 0…1 unless noted.
struct SoundSignature {
    var level: Float = 0            // overall loudness (auto-gained)
    var peak: Float = 0             // loudest sample in the latest buffer (raw)
    var bass: Float = 0
    var mid: Float = 0
    var treble: Float = 0
    var centroid: Float = 0         // "brightness" of the sound: 0 dark … 1 bright
    var pitchHz: Float = 0          // dominant frequency in Hz (0 = no clear pitch)
    var spectrum: [Float] = []      // log-spaced bars, low → high
    var onsetCount: Int = 0         // goes up by one at every sudden peak
    var onsetStrength: Float = 0    // strength of the latest peak
}

enum AudioError: Error {
    case noInput
}

final class AudioAnalyzer {
    private var engine: AVAudioEngine?

    // FFT
    private let log2n: vDSP_Length
    private let fftSize: Int
    private let half: Int
    private let fftSetup: FFTSetup
    private var window: [Float]
    private var ring: [Float]
    private var windowed: [Float]
    private var real: [Float]
    private var imag: [Float]
    private var power: [Float]

    // Frequency layout (depends on the sample rate)
    private var sampleRate: Float = 0
    private var binHz: Float = 1
    private var bandEdges: [Float] = []

    // Auto-gain and peak detection state
    private var levelRef: Float = 0
    private var bassRef: Float = 0
    private var midRef: Float = 0
    private var trebleRef: Float = 0
    private var spectrumRef: Float = 0
    private var averageRMS: Float = 0
    private var averageBass: Float = 0
    private var clock: Float = 0
    private var lastOnset: Float = -1

    private let lock = NSLock()
    private var signature = SoundSignature()

    init() {
        let log2 = max(8, min(14, Config.audioFFTLog2))
        log2n = vDSP_Length(log2)
        fftSize = 1 << log2
        half = fftSize / 2
        fftSetup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))!
        window = [Float](repeating: 0, count: fftSize)
        vDSP_hann_window(&window, vDSP_Length(fftSize), Int32(vDSP_HANN_NORM))
        ring = [Float](repeating: 0, count: fftSize)
        windowed = [Float](repeating: 0, count: fftSize)
        real = [Float](repeating: 0, count: half)
        imag = [Float](repeating: 0, count: half)
        power = [Float](repeating: 0, count: half)
        configure(sampleRate: 48000)
    }

    deinit {
        vDSP_destroy_fftsetup(fftSetup)
    }

    var isRunning: Bool { engine != nil }

    /// Starts listening to the default microphone. Call only once access is granted.
    func start() throws {
        stop()
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw AudioError.noInput }
        resetState()
        configure(sampleRate: Float(format.sampleRate))
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            self?.process(buffer)
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            throw error
        }
        self.engine = engine
    }

    func stop() {
        if let engine = engine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        engine = nil
        lock.lock()
        signature = SoundSignature()
        lock.unlock()
    }

    /// Latest signature. Safe to call from the main thread every frame.
    func snapshot() -> SoundSignature {
        lock.lock()
        defer { lock.unlock() }
        return signature
    }

    // MARK: - Analysis (runs on the audio tap thread)

    private func resetState() {
        for i in ring.indices { ring[i] = 0 }
        levelRef = 0
        bassRef = 0
        midRef = 0
        trebleRef = 0
        spectrumRef = 0
        averageRMS = 0
        averageBass = 0
        clock = 0
        lastOnset = -1
    }

    private func configure(sampleRate rate: Float) {
        sampleRate = rate
        binHz = rate / Float(fftSize)
        let bands = max(4, Config.audioSpectrumBands)
        let low: Float = 50
        let high = min(14000, rate * 0.45)
        bandEdges = (0...bands).map { low * powf(high / low, Float($0) / Float(bands)) }
    }

    private func process(_ buffer: AVAudioPCMBuffer) {
        guard let channels = buffer.floatChannelData else { return }
        let count = Int(buffer.frameLength)
        guard count > 0 else { return }
        let rate = Float(buffer.format.sampleRate)
        if rate > 0, rate != sampleRate { configure(sampleRate: rate) }
        analyse(UnsafeBufferPointer(start: channels[0], count: count))
    }

    /// Sum of FFT power between two frequencies.
    private func bandPower(_ range: ClosedRange<Float>) -> Float {
        let lo = max(1, Int(range.lowerBound / binHz))
        let hi = min(half, max(lo + 1, Int(range.upperBound / binHz)))
        guard hi > lo else { return 0 }
        var sum: Float = 0
        for k in lo..<hi { sum += power[k] }
        return sum
    }

    func analyse(_ samples: UnsafeBufferPointer<Float>) {
        let count = samples.count
        guard let base = samples.baseAddress, count > 0 else { return }

        // 1. Loudness of the new samples.
        var rms: Float = 0
        vDSP_rmsqv(base, 1, &rms, vDSP_Length(count))
        var peak: Float = 0
        vDSP_maxmgv(base, 1, &peak, vDSP_Length(count))
        if !rms.isFinite { rms = 0 }
        if !peak.isFinite { peak = 0 }

        // 2. Keep the most recent `fftSize` samples.
        if count >= fftSize {
            ring = Array(samples[(count - fftSize)...])
        } else {
            ring.removeFirst(count)
            ring.append(contentsOf: samples)
        }

        // 3. Windowed FFT → power per frequency bin.
        vDSP_vmul(ring, 1, window, 1, &windowed, 1, vDSP_Length(fftSize))
        let halfCount = half
        real.withUnsafeMutableBufferPointer { realPtr in
            imag.withUnsafeMutableBufferPointer { imagPtr in
                var split = DSPSplitComplex(realp: realPtr.baseAddress!, imagp: imagPtr.baseAddress!)
                windowed.withUnsafeBufferPointer { inPtr in
                    inPtr.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: halfCount) { complexPtr in
                        vDSP_ctoz(complexPtr, 2, &split, 1, vDSP_Length(halfCount))
                    }
                }
                vDSP_fft_zrip(fftSetup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                vDSP_zvmags(&split, 1, &power, 1, vDSP_Length(halfCount))
            }
        }
        // Scale so a band's summed power is roughly its RMS² (Hann window compensated).
        var scale: Float = 16.0 / (Float(fftSize) * Float(fftSize)) / 3.0
        vDSP_vsmul(power, 1, &scale, &power, 1, vDSP_Length(half))
        power[0] = 0

        // 4. Bass / mid / treble.
        let bassRaw = sqrtf(bandPower(Config.bassRange))
        let midRaw = sqrtf(bandPower(Config.midRange))
        let trebleRaw = sqrtf(bandPower(Config.trebleRange))

        // 5. Auto-gain: follow the loudest recent level, then let it relax slowly.
        let seconds = Float(count) / max(1, sampleRate)
        clock += seconds
        let decay = expf(-seconds / max(0.5, Config.audioAGCSeconds))
        let floor = Config.audioMinFullScale
        let gate = Config.audioNoiseGate
        levelRef = max(rms, levelRef * decay, floor)
        bassRef = max(bassRaw, bassRef * decay, floor * 0.5)
        midRef = max(midRaw, midRef * decay, floor * 0.35)
        trebleRef = max(trebleRaw, trebleRef * decay, floor * 0.15)

        // `open` fades everything out as the input drops to the noise floor.
        let open = clamp01((rms - gate) / max(gate, 1e-6))
        let level = powf(clamp01((rms - gate) / max(levelRef - gate, 1e-6)), 0.6)
        let bass = powf(clamp01(bassRaw / bassRef), 0.8) * open
        let mid = powf(clamp01(midRaw / midRef), 0.8) * open
        let treble = powf(clamp01(trebleRaw / trebleRef), 0.8) * open

        // 6. Spectrum bars (log-spaced, with a gentle tilt so highs are visible).
        let bands = bandEdges.count - 1
        var bars = [Float](repeating: 0, count: bands)
        var loudest: Float = 0
        for i in 0..<bands {
            let f0 = bandEdges[i]
            let f1 = bandEdges[i + 1]
            let centre = sqrtf(f0 * f1)
            var value: Float
            if (f1 - f0) / binHz < 1.5 {
                // Narrow band: interpolate between the two nearest bins.
                let position = min(Float(half - 2), max(1, centre / binHz))
                let k = Int(position)
                let fraction = position - Float(k)
                value = power[k] * (1 - fraction) + power[k + 1] * fraction
            } else {
                let lo = max(1, Int(f0 / binHz))
                let hi = min(half, max(lo + 1, Int(f1 / binHz)))
                var sum: Float = 0
                for k in lo..<hi { sum += power[k] }
                value = sum / Float(hi - lo)
            }
            value = sqrtf(max(0, value)) * sqrtf(centre / 100)
            bars[i] = value
            loudest = max(loudest, value)
        }
        spectrumRef = max(loudest, spectrumRef * decay, floor * 0.05)
        for i in 0..<bands {
            bars[i] = powf(clamp01(bars[i] / spectrumRef), 0.7) * open
        }

        // 7. Spectral centroid (brightness) and dominant pitch.
        var weighted: Float = 0
        var total: Float = 0
        let cLo = max(1, Int(60 / binHz))
        let cHi = min(half, Int(8000 / binHz))
        if cHi > cLo {
            for k in cLo..<cHi {
                let amplitude = sqrtf(power[k])
                weighted += amplitude * Float(k) * binHz
                total += amplitude
            }
        }
        var centroid: Float? = nil
        if total > 0, open > 0.2 {
            let hz = max(1, weighted / total)
            centroid = clamp01((log2f(hz) - log2f(150)) / (log2f(5000) - log2f(150)))
        }

        var pitch: Float = 0
        let pLo = max(2, Int(70 / binHz))
        let pHi = min(half - 1, Int(2000 / binHz))
        if pHi > pLo, open > 0.3 {
            var best = pLo
            var mean: Float = 0
            for k in pLo..<pHi {
                mean += power[k]
                if power[k] > power[best] { best = k }
            }
            mean /= Float(pHi - pLo)
            // Only trust it if one bin clearly stands out and carries real energy.
            if power[best] > mean * 8, power[best] > 0.02 * rms * rms {
                // Parabolic interpolation around the strongest bin for a finer estimate.
                let a = log10f(max(power[best - 1], 1e-20))
                let b = log10f(max(power[best], 1e-20))
                let c = log10f(max(power[best + 1], 1e-20))
                let denominator = a - 2 * b + c
                let shift = denominator == 0 ? 0 : 0.5 * (a - c) / denominator
                pitch = (Float(best) + max(-0.5, min(0.5, shift))) * binHz
            }
        }

        // 8. Sudden peaks: louder than the recent average by a set ratio.
        var isOnset = false
        var strength: Float = 0
        if rms > gate * 2, clock - lastOnset > 0.12 {
            let loudJump = averageRMS > 0 ? rms / averageRMS : 0
            let bassJump = averageBass > 0 ? bassRaw / averageBass : 0
            let jump = max(loudJump, bassJump)
            if jump > Config.audioOnsetRatio {
                isOnset = true
                strength = max(level, clamp01((jump - 1) / 3))
                lastOnset = clock
            }
        }
        if isOnset {
            // Jump the averages up so a sustained sound counts as one peak, not many.
            averageRMS = max(averageRMS, rms)
            averageBass = max(averageBass, bassRaw)
        } else {
            let blend = 1 - expf(-seconds / 0.35)
            averageRMS += (rms - averageRMS) * blend
            averageBass += (bassRaw - averageBass) * blend
        }

        // 9. Publish.
        lock.lock()
        signature.level = level
        signature.peak = peak
        signature.bass = bass
        signature.mid = mid
        signature.treble = treble
        if let centroid = centroid { signature.centroid = centroid }
        signature.pitchHz = pitch
        signature.spectrum = bars
        if isOnset {
            signature.onsetCount += 1
            signature.onsetStrength = strength
        }
        lock.unlock()
    }
}
