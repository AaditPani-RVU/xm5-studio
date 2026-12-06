import Foundation
import os

/// Built-in test signal generator settings (used to verify the engine end to end).
public struct GeneratorSettings: Equatable, Sendable {
    public enum Waveform: String, CaseIterable, Codable, Sendable, Identifiable {
        case sine, pinkNoise, whiteNoise, sweep
        public var id: String { rawValue }
        public var displayName: String {
            switch self {
            case .sine: "Sine"
            case .pinkNoise: "Pink noise"
            case .whiteNoise: "White noise"
            case .sweep: "Log sweep"
            }
        }
    }
    public var enabled = false
    public var waveform: Waveform = .pinkNoise
    public var frequency: Double = 1000
    public var levelDB: Double = -18
    public init() {}
}

/// Everything the real-time thread needs. Built on the main thread, handed over through a mailbox.
public struct DSPParameters: Equatable, Sendable {
    public var filters: [FilterSpec] = []
    public var preampDB: Double = 0
    public var bypass = false
    public var limiterEnabled = true
    public var generator = GeneratorSettings()
    public init() {}
}

/// Values written by the audio thread and read by the UI. Single-writer; aligned scalar
/// loads/stores are atomic on arm64, and slightly stale reads are harmless for metering.
public final class DSPTelemetry: @unchecked Sendable {
    public var inputPeak: Float = 0
    public var outputPeakL: Float = 0
    public var outputPeakR: Float = 0
    public var outputRMSL: Float = 0
    public var outputRMSR: Float = 0
    public var limiterGainReductionDB: Float = 0
    public var callbackCount: UInt64 = 0
    public var framesProcessed: UInt64 = 0
    public var lastBufferFrames: Int = 0
    /// Fraction of the buffer period spent in DSP (exponential moving average) and its peak.
    public var dspLoad: Double = 0
    public var dspLoadPeak: Double = 0
    public var overloads: UInt64 = 0
    public var nonFiniteResets: UInt64 = 0
    public init() {}
}

/// Lock-free-for-the-reader ring of mono samples used by the spectrum / waveform views.
public final class SampleRing: @unchecked Sendable {
    public let capacity: Int
    private let mask: Int
    private let buffer: UnsafeMutablePointer<Float>
    public private(set) var writeIndex: Int = 0

    public init(capacityPowerOfTwo: Int = 16384) {
        var c = 1
        while c < capacityPowerOfTwo { c <<= 1 }
        capacity = c; mask = c - 1
        buffer = .allocate(capacity: c)
        buffer.initialize(repeating: 0, count: c)
    }
    deinit { buffer.deallocate() }

    /// Real-time safe: writes the stereo average.
    public func write(_ l: UnsafePointer<Float>, _ r: UnsafePointer<Float>, count: Int) {
        var w = writeIndex
        for i in 0..<count {
            buffer[w & mask] = 0.5 * (l[i] + r[i])
            w &+= 1
        }
        writeIndex = w
    }

    /// Copies the most recent `count` samples (oldest first).
    public func copyLatest(_ count: Int, into dst: UnsafeMutablePointer<Float>) {
        let n = min(count, capacity)
        let end = writeIndex
        let start = end &- n
        for i in 0..<n { dst[i] = buffer[(start &+ i) & mask] }
    }
}

private struct FilterSlot {
    var target = FilterSpec.identity
    var type: FilterType = .peaking
    var freq = 1000.0
    var gain = 0.0
    var q = 0.707
    var mix = 0.0
    var c = BiquadCoefficients.passthrough
    var l1 = 0.0, l2 = 0.0, r1 = 0.0, r2 = 0.0
    var needsDesign = true

    mutating func resetState() { l1 = 0; l2 = 0; r1 = 0; r2 = 0 }
}

/// The real-time DSP chain:
///   input → [test generator] → dry copy → preamp → biquad cascade → limiter → bypass crossfade → output
///
/// * `process` never allocates, locks (only `trylock`), or calls into Objective-C.
/// * Filter parameters glide with a 20 ms one-pole; coefficient redesign happens every 32 samples.
/// * Enabling/disabling a stage or changing its topology is a 15 ms wet/dry crossfade per stage.
/// * Bypass is a 20 ms crossfade; when fully bypassed the output is bit-identical to the input.
public final class DSPProcessor: @unchecked Sendable {
    public static let maxFilters = 24
    public static let subBlock = 32

    public let maxFrames: Int
    public private(set) var sampleRate: Double
    public let telemetry = DSPTelemetry()
    public let inputRing = SampleRing()
    public let outputRing = SampleRing()

    // Mailbox (main thread writes under lock; audio thread uses trylock).
    private let lock: UnsafeMutablePointer<os_unfair_lock>
    private let mbFilters: UnsafeMutablePointer<FilterSpec>
    private var mbCount = 0
    private var mbPreamp = 0.0
    private var mbBypass = false
    private var mbLimiter = true
    private var mbGenerator = GeneratorSettings()
    private var mbVersion: UInt64 = 0
    private var seenVersion: UInt64 = .max

    // Audio-thread state.
    private let slots: UnsafeMutablePointer<FilterSlot>
    private var targetCount = 0
    private var preampTarget = 1.0, preampGain = 1.0
    private var wetTarget = 1.0, wet = 1.0
    private var limiterEnabled = true
    private var limiterGain = 1.0
    private var generator = GeneratorSettings()
    private var genGain = 0.0
    private var genPhase = 0.0
    private var sweepTime = 0.0
    private var rng: UInt32 = 0x9E37_79B9
    private var pink = (0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0)
    private let dryL: UnsafeMutablePointer<Float>
    private let dryR: UnsafeMutablePointer<Float>

    // Derived constants.
    private var smoothK = 0.0
    private var mixStep = 0.0
    private var wetStep = 0.0
    private var limiterRelease = 0.0
    public static let limiterThreshold = 0.966 // ≈ −0.3 dBFS

    public init(sampleRate: Double = 48000, maxFrames: Int = 4096) {
        self.sampleRate = sampleRate
        self.maxFrames = maxFrames
        lock = .allocate(capacity: 1)
        lock.initialize(to: os_unfair_lock())
        mbFilters = .allocate(capacity: Self.maxFilters)
        mbFilters.initialize(repeating: .identity, count: Self.maxFilters)
        slots = .allocate(capacity: Self.maxFilters)
        slots.initialize(repeating: FilterSlot(), count: Self.maxFilters)
        dryL = .allocate(capacity: maxFrames); dryL.initialize(repeating: 0, count: maxFrames)
        dryR = .allocate(capacity: maxFrames); dryR.initialize(repeating: 0, count: maxFrames)
        updateDerived()
    }

    deinit {
        lock.deallocate(); mbFilters.deallocate(); slots.deallocate()
        dryL.deallocate(); dryR.deallocate()
    }

    /// Call only while the audio thread is not running (before start / after stop).
    public func prepare(sampleRate: Double) {
        self.sampleRate = sampleRate
        updateDerived()
        for i in 0..<Self.maxFilters {
            slots[i].resetState()
            slots[i].needsDesign = true
        }
        limiterGain = 1
    }

    private func updateDerived() {
        let tau = 0.020
        smoothK = 1 - exp(-Double(Self.subBlock) / (tau * sampleRate))
        mixStep = 1 / (0.015 * sampleRate)
        wetStep = 1 / (0.020 * sampleRate)
        limiterRelease = exp(-1 / (0.080 * sampleRate))
    }

    // MARK: Main-thread API

    public func setParameters(_ p: DSPParameters) {
        os_unfair_lock_lock(lock)
        let n = min(p.filters.count, Self.maxFilters)
        for i in 0..<n { mbFilters[i] = p.filters[i] }
        mbCount = n
        mbPreamp = p.preampDB
        mbBypass = p.bypass
        mbLimiter = p.limiterEnabled
        mbGenerator = p.generator
        mbVersion &+= 1
        os_unfair_lock_unlock(lock)
    }

    func slotState(_ i: Int) -> (FilterType, Double, Double, Double, Double) {
        (slots[i].type, slots[i].freq, slots[i].gain, slots[i].q, slots[i].mix)
    }

    // MARK: Real-time API

    private func pullParameters() {
        guard os_unfair_lock_trylock(lock) else { return }
        if mbVersion != seenVersion {
            let first = seenVersion == .max
            seenVersion = mbVersion
            targetCount = mbCount
            for i in 0..<Self.maxFilters {
                slots[i].target = i < mbCount ? mbFilters[i] : .identity
            }
            preampTarget = pow(10, min(max(mbPreamp, -60), 24) / 20)
            wetTarget = mbBypass ? 0 : 1
            limiterEnabled = mbLimiter
            generator = mbGenerator
            if first {
                // Start in the requested state rather than fading in from defaults.
                wet = wetTarget
                preampGain = preampTarget
                for i in 0..<targetCount where slots[i].target.enabled {
                    let t = slots[i].target
                    slots[i].type = t.type; slots[i].freq = t.frequency; slots[i].gain = t.gainDB; slots[i].q = t.q
                    slots[i].needsDesign = true; slots[i].mix = 1
                }
            }
        }
        os_unfair_lock_unlock(lock)
    }

    /// Processes a stereo buffer in place. Real-time safe.
    public func process(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frames: Int) {
        var offset = 0
        while offset < frames {
            let n = min(frames - offset, maxFrames)
            processChunk(left + offset, right + offset, n)
            offset += n
        }
        telemetry.callbackCount &+= 1
        telemetry.framesProcessed &+= UInt64(frames)
        telemetry.lastBufferFrames = frames
    }

    private func processChunk(_ L: UnsafeMutablePointer<Float>, _ R: UnsafeMutablePointer<Float>, _ frames: Int) {
        pullParameters()
        renderGenerator(L, R, frames)

        var inPeak: Float = 0
        for i in 0..<frames { inPeak = max(inPeak, max(abs(L[i]), abs(R[i]))) }
        telemetry.inputPeak = max(telemetry.inputPeak, inPeak)
        inputRing.write(L, R, count: frames)

        dryL.update(from: L, count: frames)
        dryR.update(from: R, count: frames)

        var offset = 0
        while offset < frames {
            let n = min(Self.subBlock, frames - offset)
            let l = L + offset, r = R + offset
            // Preamp with per-sample linear ramp.
            let g0 = preampGain
            let g1 = preampGain + (preampTarget - preampGain) * smoothK
            let gStep = (g1 - g0) / Double(n)
            var g = g0
            for i in 0..<n { g += gStep; l[i] = Float(Double(l[i]) * g); r[i] = Float(Double(r[i]) * g) }
            preampGain = abs(g1 - preampTarget) < 1e-6 ? preampTarget : g1

            for s in 0..<Self.maxFilters {
                processSlot(s, l, r, n)
            }
            offset += n
        }

        if limiterEnabled { applyLimiter(L, R, frames) } else {
            telemetry.limiterGainReductionDB = 0
            for i in 0..<frames { L[i] = min(max(L[i], -1), 1); R[i] = min(max(R[i], -1), 1) }
        }

        // Bypass crossfade.
        if wet == wetTarget {
            if wet == 0 {
                L.update(from: dryL, count: frames)
                R.update(from: dryR, count: frames)
            }
        } else {
            var w = wet
            let step = wetTarget > wet ? wetStep : -wetStep
            for i in 0..<frames {
                w = min(max(w + step, 0), 1)
                let wf = Float(w)
                L[i] = dryL[i] + wf * (L[i] - dryL[i])
                R[i] = dryR[i] + wf * (R[i] - dryR[i])
            }
            wet = w
        }

        // Output metering.
        var pl: Float = 0, pr: Float = 0, sl: Float = 0, sr: Float = 0
        for i in 0..<frames {
            let a = L[i], b = R[i]
            pl = max(pl, abs(a)); pr = max(pr, abs(b))
            sl += a * a; sr += b * b
        }
        telemetry.outputPeakL = max(telemetry.outputPeakL, pl)
        telemetry.outputPeakR = max(telemetry.outputPeakR, pr)
        let inv = 1 / Float(max(frames, 1))
        telemetry.outputRMSL = (sl * inv).squareRoot()
        telemetry.outputRMSR = (sr * inv).squareRoot()
        outputRing.write(L, R, count: frames)
    }

    @inline(__always)
    private func processSlot(_ s: Int, _ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>, _ n: Int) {
        let slot = slots + s
        let t = slot.pointee.target
        let wantOn = s < targetCount && t.enabled
        let typeMatches = t.type == slot.pointee.type

        // Fully silent slot: adopt the new topology instantly (no glide from stale values).
        if slot.pointee.mix <= 0 {
            if !wantOn { return }
            slot.pointee.type = t.type
            slot.pointee.freq = t.frequency
            slot.pointee.gain = t.gainDB
            slot.pointee.q = t.q
            slot.pointee.resetState()
            slot.pointee.needsDesign = true
        } else if typeMatches {
            // Glide parameters (frequency in the log domain).
            var changed = false
            let lf = log(max(slot.pointee.freq, 1)), lt = log(max(t.frequency, 1))
            if abs(lf - lt) > 1e-5 { slot.pointee.freq = exp(lf + (lt - lf) * smoothK); changed = true }
            else if slot.pointee.freq != t.frequency { slot.pointee.freq = t.frequency; changed = true }
            if abs(slot.pointee.gain - t.gainDB) > 1e-4 { slot.pointee.gain += (t.gainDB - slot.pointee.gain) * smoothK; changed = true }
            else if slot.pointee.gain != t.gainDB { slot.pointee.gain = t.gainDB; changed = true }
            if abs(slot.pointee.q - t.q) > 1e-5 { slot.pointee.q += (t.q - slot.pointee.q) * smoothK; changed = true }
            else if slot.pointee.q != t.q { slot.pointee.q = t.q; changed = true }
            if changed { slot.pointee.needsDesign = true }
        }

        if slot.pointee.needsDesign {
            slot.pointee.c = BiquadCoefficients.design(slot.pointee.type, frequency: slot.pointee.freq,
                                                       gainDB: slot.pointee.gain, q: slot.pointee.q, sampleRate: sampleRate)
            slot.pointee.needsDesign = false
        }

        let mixTarget: Double = (wantOn && t.type == slot.pointee.type) ? 1 : 0
        let m0 = slot.pointee.mix
        let m1 = mixTarget >= m0 ? min(m0 + mixStep * Double(n), 1) : max(m0 - mixStep * Double(n), 0)
        slot.pointee.mix = m1

        let c = slot.pointee.c
        var l1 = slot.pointee.l1, l2 = slot.pointee.l2, r1 = slot.pointee.r1, r2 = slot.pointee.r2
        if m0 == 1 && m1 == 1 {
            for i in 0..<n {
                let xl = Double(l[i]), xr = Double(r[i])
                let yl = c.b0 * xl + l1; l1 = c.b1 * xl - c.a1 * yl + l2; l2 = c.b2 * xl - c.a2 * yl
                let yr = c.b0 * xr + r1; r1 = c.b1 * xr - c.a1 * yr + r2; r2 = c.b2 * xr - c.a2 * yr
                l[i] = Float(yl); r[i] = Float(yr)
            }
        } else {
            let dm = (m1 - m0) / Double(n)
            var m = m0
            for i in 0..<n {
                m += dm
                let xl = Double(l[i]), xr = Double(r[i])
                let yl = c.b0 * xl + l1; l1 = c.b1 * xl - c.a1 * yl + l2; l2 = c.b2 * xl - c.a2 * yl
                let yr = c.b0 * xr + r1; r1 = c.b1 * xr - c.a1 * yr + r2; r2 = c.b2 * xr - c.a2 * yr
                l[i] = Float(xl + m * (yl - xl)); r[i] = Float(xr + m * (yr - xr))
            }
        }
        if !(l1.isFinite && l2.isFinite && r1.isFinite && r2.isFinite) {
            l1 = 0; l2 = 0; r1 = 0; r2 = 0
            telemetry.nonFiniteResets &+= 1
        }
        slot.pointee.l1 = l1; slot.pointee.l2 = l2; slot.pointee.r1 = r1; slot.pointee.r2 = r2
        if m1 <= 0 { slot.pointee.resetState() }
    }

    /// Instant-attack, smooth-release stereo-linked peak limiter. Guarantees |y| ≤ threshold.
    private func applyLimiter(_ L: UnsafeMutablePointer<Float>, _ R: UnsafeMutablePointer<Float>, _ frames: Int) {
        let thr = Self.limiterThreshold
        var g = limiterGain
        var minG = 1.0
        for i in 0..<frames {
            var a = Double(L[i]), b = Double(R[i])
            if !a.isFinite { a = 0 }
            if !b.isFinite { b = 0 }
            let peak = max(abs(a), abs(b))
            let target = peak > thr ? thr / peak : 1
            if target < g { g = target } else { g = target - (target - g) * limiterRelease }
            minG = min(minG, g)
            L[i] = Float(a * g); R[i] = Float(b * g)
        }
        limiterGain = g
        telemetry.limiterGainReductionDB = Float(20 * log10(max(minG, 1e-6)))
    }

    @inline(__always) private func nextNoise() -> Double {
        rng ^= rng << 13; rng ^= rng >> 17; rng ^= rng << 5
        return Double(rng) / Double(UInt32.max) * 2 - 1
    }

    private func renderGenerator(_ L: UnsafeMutablePointer<Float>, _ R: UnsafeMutablePointer<Float>, _ frames: Int) {
        let target = generator.enabled ? pow(10, min(generator.levelDB, 0) / 20) : 0
        if target == 0 && genGain == 0 { return }
        let step = 1 / (0.010 * sampleRate)
        let twoPi = 2 * Double.pi
        let sweepDuration = 8.0
        for i in 0..<frames {
            genGain = target > genGain ? min(genGain + step * target, target) : max(genGain - step * max(target, 0.05), target)
            var v: Double
            switch generator.waveform {
            case .sine:
                genPhase += twoPi * generator.frequency / sampleRate
                if genPhase > twoPi { genPhase -= twoPi }
                v = sin(genPhase)
            case .sweep:
                let f = 20 * pow(1000, sweepTime / sweepDuration)
                sweepTime += 1 / sampleRate
                if sweepTime >= sweepDuration { sweepTime = 0 }
                genPhase += twoPi * f / sampleRate
                if genPhase > twoPi { genPhase -= twoPi }
                v = sin(genPhase)
            case .whiteNoise:
                v = nextNoise() * 0.5
            case .pinkNoise:
                let w = nextNoise()
                pink.0 = 0.99886 * pink.0 + w * 0.0555179
                pink.1 = 0.99332 * pink.1 + w * 0.0750759
                pink.2 = 0.96900 * pink.2 + w * 0.1538520
                pink.3 = 0.86650 * pink.3 + w * 0.3104856
                pink.4 = 0.55000 * pink.4 + w * 0.5329522
                pink.5 = -0.7616 * pink.5 - w * 0.0168980
                v = (pink.0 + pink.1 + pink.2 + pink.3 + pink.4 + pink.5 + pink.6 + w * 0.5362) * 0.11
                pink.6 = w * 0.115926
            }
            let s = Float(v * genGain)
            L[i] += s; R[i] += s
        }
    }
}

extension DSPProcessor {
    /// Test hook: current smoothed state of one slot (type, frequency, gain, q, mix).
    func debugSlot(_ i: Int) -> (FilterType, Double, Double, Double, Double) {
        let s = slotState(i)
        return s
    }
}
