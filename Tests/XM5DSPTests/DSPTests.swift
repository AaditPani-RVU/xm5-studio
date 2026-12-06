import Foundation
import Testing
@testable import XM5DSP

private let fs = 48000.0

/// Runs a sine through the processor and returns the steady-state output RMS / input RMS in dB.
private func measuredGainDB(_ proc: DSPProcessor, frequency: Double, amplitude: Float = 0.1, seconds: Double = 0.6) -> Double {
    let frames = Int(fs * seconds)
    let block = 512
    var l = [Float](repeating: 0, count: block), r = l
    var phase = 0.0
    var inSq = 0.0, outSq = 0.0
    var done = 0
    while done < frames {
        for i in 0..<block {
            let s = amplitude * Float(sin(phase)); phase += 2 * .pi * frequency / fs
            l[i] = s; r[i] = s
        }
        let input = l
        l.withUnsafeMutableBufferPointer { lp in r.withUnsafeMutableBufferPointer { rp in
            proc.process(left: lp.baseAddress!, right: rp.baseAddress!, frames: block)
        } }
        if done > frames / 2 { // skip transients and parameter glides
            for i in 0..<block { inSq += Double(input[i] * input[i]); outSq += Double(l[i] * l[i]) }
        }
        done += block
    }
    return 10 * log10(outSq / inSq)
}

private func processor(filters: [FilterSpec], preamp: Double = 0, bypass: Bool = false, limiter: Bool = false) -> DSPProcessor {
    let p = DSPProcessor(sampleRate: fs)
    var params = DSPParameters()
    params.filters = filters
    params.preampDB = preamp
    params.bypass = bypass
    params.limiterEnabled = limiter
    p.setParameters(params)
    return p
}

@Suite("Biquad coefficient design")
struct CoefficientTests {
    @Test("Peaking filter hits its gain at the centre frequency", arguments: [-12.0, -6.0, 3.0, 12.0])
    func peakingCentreGain(gain: Double) {
        let c = BiquadCoefficients.design(.peaking, frequency: 1000, gainDB: gain, q: 1.41, sampleRate: fs)
        #expect(abs(c.magnitudeDB(atFrequency: 1000, sampleRate: fs) - gain) < 0.01)
        #expect(abs(c.magnitudeDB(atFrequency: 20, sampleRate: fs)) < 0.1)
        #expect(abs(c.magnitudeDB(atFrequency: 20000, sampleRate: fs)) < 0.2)
    }

    @Test func zeroGainPeakingIsIdentity() {
        let c = BiquadCoefficients.design(.peaking, frequency: 1000, gainDB: 0, q: 1, sampleRate: fs)
        for f in [20.0, 100, 1000, 10000, 20000] { #expect(abs(c.magnitudeDB(atFrequency: f, sampleRate: fs)) < 1e-9) }
    }

    @Test func shelves() {
        let ls = BiquadCoefficients.design(.lowShelf, frequency: 105, gainDB: 6, q: 0.707, sampleRate: fs)
        #expect(abs(ls.magnitudeDB(atFrequency: 15, sampleRate: fs) - 6) < 0.2)
        #expect(abs(ls.magnitudeDB(atFrequency: 105, sampleRate: fs) - 3) < 0.1) // half gain at corner
        #expect(abs(ls.magnitudeDB(atFrequency: 5000, sampleRate: fs)) < 0.05)
        let hs = BiquadCoefficients.design(.highShelf, frequency: 8000, gainDB: -6, q: 0.707, sampleRate: fs)
        #expect(abs(hs.magnitudeDB(atFrequency: 20000, sampleRate: fs) + 6) < 0.3)
        #expect(abs(hs.magnitudeDB(atFrequency: 100, sampleRate: fs)) < 0.05)
    }

    @Test func passFiltersAndNotch() {
        let lp = BiquadCoefficients.design(.lowPass, frequency: 1000, gainDB: 0, q: 0.7071, sampleRate: fs)
        #expect(abs(lp.magnitudeDB(atFrequency: 1000, sampleRate: fs) + 3.01) < 0.05)
        #expect(lp.magnitudeDB(atFrequency: 10000, sampleRate: fs) < -38)
        #expect(abs(lp.magnitudeDB(atFrequency: 20, sampleRate: fs)) < 0.01)
        let hp = BiquadCoefficients.design(.highPass, frequency: 1000, gainDB: 0, q: 0.7071, sampleRate: fs)
        #expect(abs(hp.magnitudeDB(atFrequency: 1000, sampleRate: fs) + 3.01) < 0.05)
        #expect(hp.magnitudeDB(atFrequency: 100, sampleRate: fs) < -38)
        let n = BiquadCoefficients.design(.notch, frequency: 1000, gainDB: 0, q: 5, sampleRate: fs)
        #expect(n.magnitudeDB(atFrequency: 1000, sampleRate: fs) < -60)
        #expect(abs(n.magnitudeDB(atFrequency: 100, sampleRate: fs)) < 0.05)
    }

    @Test("Every design across the parameter space is stable")
    func stability() {
        for type in FilterType.allCases {
            for f in [1.0, 10, 20, 100, 1000, 10000, 20000, 23900, 30000] {
                for q in [0.01, 0.1, 0.7, 5, 30, 100] {
                    for g in [-30.0, -12, 0, 12, 30] {
                        for rate in [44100.0, 48000, 96000] {
                            let c = BiquadCoefficients.design(type, frequency: f, gainDB: g, q: q, sampleRate: rate)
                            #expect(c.isStable, "\(type) f=\(f) q=\(q) g=\(g) fs=\(rate)")
                            let finite = [c.b0, c.b1, c.b2, c.a1, c.a2].allSatisfy { $0.isFinite }
                            #expect(finite)
                        }
                    }
                }
            }
        }
    }
}

@Suite("Real-time processor")
struct ProcessorTests {
    @Test("Processed sine matches the analytic response", arguments: [60.0, 250, 1000, 4000, 12000])
    func processedMatchesAnalytic(freq: Double) {
        let filters = [
            FilterSpec(type: .peaking, frequency: 1000, gainDB: 6, q: 1.41),
            FilterSpec(type: .lowShelf, frequency: 105, gainDB: 4, q: 0.65),
            FilterSpec(type: .highShelf, frequency: 8000, gainDB: -3, q: 0.7),
        ]
        let expected = FrequencyResponse.responseDB(filters: filters, sampleRate: fs, frequencies: [freq])[0]
        let measured = measuredGainDB(processor(filters: filters), frequency: freq)
        #expect(abs(measured - expected) < 0.1, "f=\(freq) expected \(expected) measured \(measured)")
    }

    @Test func preampScalesOutput() {
        #expect(abs(measuredGainDB(processor(filters: [], preamp: -6), frequency: 1000) + 6) < 0.02)
        #expect(abs(measuredGainDB(processor(filters: [], preamp: 3), frequency: 1000) - 3) < 0.02)
    }

    @Test func disabledFilterHasNoEffect() {
        let p = processor(filters: [FilterSpec(type: .peaking, enabled: false, frequency: 1000, gainDB: 12, q: 1)])
        #expect(abs(measuredGainDB(p, frequency: 1000)) < 0.001)
    }

    @Test("Bypass restores the original signal bit-for-bit")
    func bypassIsBitExact() {
        let p = processor(filters: [FilterSpec(type: .peaking, frequency: 1000, gainDB: 12, q: 1)], preamp: -3, bypass: true, limiter: true)
        var l = (0..<4096).map { Float(sin(Double($0) * 0.07)) * 0.5 }
        var r = (0..<4096).map { Float(cos(Double($0) * 0.031)) * 0.5 }
        let l0 = l, r0 = r
        l.withUnsafeMutableBufferPointer { lp in r.withUnsafeMutableBufferPointer { rp in
            p.process(left: lp.baseAddress!, right: rp.baseAddress!, frames: 4096)
        } }
        #expect(l == l0)
        #expect(r == r0)
    }

    @Test("Enabling EQ changes the output; toggling bypass back restores it")
    func enableChangesOutput() {
        let filters = [FilterSpec(type: .peaking, frequency: 1000, gainDB: 9, q: 1)]
        let on = processor(filters: filters)
        let g9 = measuredGainDB(on, frequency: 1000)
        #expect(abs(g9 - 9) < 0.05, "measured \(g9)")
        var params = DSPParameters(); params.filters = filters; params.limiterEnabled = false
        params.bypass = true
        on.setParameters(params)
        #expect(abs(measuredGainDB(on, frequency: 1000)) < 0.001)
    }

    @Test("Limiter prevents clipping even with +24 dB of boost")
    func limiterPreventsClipping() {
        let p = processor(filters: [FilterSpec(type: .peaking, frequency: 100, gainDB: 12, q: 1)], preamp: 12, limiter: true)
        var maxOut: Float = 0
        var phase = 0.0
        var l = [Float](repeating: 0, count: 256), r = l
        for _ in 0..<400 {
            for i in 0..<256 { l[i] = Float(sin(phase)) * 0.9; r[i] = l[i]; phase += 2 * .pi * 100 / fs }
            l.withUnsafeMutableBufferPointer { lp in r.withUnsafeMutableBufferPointer { rp in
                p.process(left: lp.baseAddress!, right: rp.baseAddress!, frames: 256)
            } }
            maxOut = max(maxOut, l.map(abs).max()!, r.map(abs).max()!)
        }
        #expect(maxOut <= Float(DSPProcessor.limiterThreshold) + 1e-6)
        #expect(p.telemetry.limiterGainReductionDB < -10)
    }

    @Test("Without the limiter, output is still hard-clamped to ±1")
    func hardClamp() {
        let p = processor(filters: [], preamp: 12, limiter: false)
        var l = [Float](repeating: 0.9, count: 2048), r = l
        l.withUnsafeMutableBufferPointer { lp in r.withUnsafeMutableBufferPointer { rp in
            p.process(left: lp.baseAddress!, right: rp.baseAddress!, frames: 2048)
        } }
        #expect(l.allSatisfy { abs($0) <= 1 })
    }

    @Test("Parameter changes glide without discontinuities")
    func parameterChangeIsSmooth() {
        let p = processor(filters: [FilterSpec(type: .peaking, frequency: 1000, gainDB: 0, q: 1)])
        var phase = 0.0
        var prev: Float = 0
        var maxStep: Float = 0
        var l = [Float](repeating: 0, count: 64), r = l
        let inc = 2 * Double.pi * 200 / fs
        for block in 0..<1500 {
            if block == 300 { // abrupt +12 dB jump, a topology change and bypass toggle
                var params = DSPParameters(); params.limiterEnabled = false
                params.filters = [FilterSpec(type: .peaking, frequency: 200, gainDB: 12, q: 1)]
                p.setParameters(params)
            }
            if block == 700 {
                var params = DSPParameters(); params.limiterEnabled = false
                params.filters = [FilterSpec(type: .lowShelf, frequency: 400, gainDB: -12, q: 0.7)]
                p.setParameters(params)
            }
            if block == 1100 {
                var params = DSPParameters(); params.limiterEnabled = false; params.bypass = true
                params.filters = [FilterSpec(type: .lowShelf, frequency: 400, gainDB: -12, q: 0.7)]
                p.setParameters(params)
            }
            for i in 0..<64 { l[i] = Float(sin(phase)) * 0.1; r[i] = l[i]; phase += inc }
            l.withUnsafeMutableBufferPointer { lp in r.withUnsafeMutableBufferPointer { rp in
                p.process(left: lp.baseAddress!, right: rp.baseAddress!, frames: 64)
            } }
            for v in l { if block > 10 { maxStep = max(maxStep, abs(v - prev)) }; prev = v }
        }
        // A 200 Hz sine at amplitude 0.4 (after +12 dB) moves at most ~0.0105 per sample.
        // A click would show up as a jump several times larger.
        #expect(maxStep < 0.02, "max sample-to-sample step \(maxStep)")
    }

    @Test func noiseInputStaysFinite() {
        let p = processor(filters: (0..<24).map { FilterSpec(type: FilterType.allCases[$0 % 6], frequency: 20 * pow(1.3, Double($0)), gainDB: 12, q: 8) }, limiter: true)
        var l = (0..<512).map { _ in Float.random(in: -1...1) }, r = l
        for _ in 0..<200 {
            l.withUnsafeMutableBufferPointer { lp in r.withUnsafeMutableBufferPointer { rp in
                p.process(left: lp.baseAddress!, right: rp.baseAddress!, frames: 512)
            } }
            let finite = l.allSatisfy { $0.isFinite }
            #expect(finite)
            for i in 0..<512 { l[i] = Float.random(in: -1...1); r[i] = l[i] }
        }
    }

    @Test func generatorProducesSignal() {
        let p = DSPProcessor(sampleRate: fs)
        var params = DSPParameters(); params.generator.enabled = true; params.generator.waveform = .sine
        params.generator.levelDB = -6; params.limiterEnabled = false
        p.setParameters(params)
        var l = [Float](repeating: 0, count: 4800), r = l
        l.withUnsafeMutableBufferPointer { lp in r.withUnsafeMutableBufferPointer { rp in
            p.process(left: lp.baseAddress!, right: rp.baseAddress!, frames: 4800)
        } }
        let peak = l.suffix(2400).map(abs).max()!
        #expect(abs(20 * log10(Double(peak)) + 6) < 0.1)
    }
}

@Suite("Spectrum analyser")
struct AnalyzerTests {
    @Test func fullScaleSineReadsNearZeroDB() {
        let ring = SampleRing()
        let n = 8192
        let f = 1000.0
        let l = (0..<n).map { Float(sin(2 * .pi * f * Double($0) / fs)) }
        l.withUnsafeBufferPointer { ring.write($0.baseAddress!, $0.baseAddress!, count: n) }
        let a = SpectrumAnalyzer()
        let bands = a.instantaneousBands(from: ring, sampleRate: fs)
        let peakBand = bands.indices.max { bands[$0] < bands[$1] }!
        #expect(abs(bands[peakBand]) < 1.5)
        #expect(abs(a.bandFrequencies[peakBand] - f) / f < 0.2)
    }
}

