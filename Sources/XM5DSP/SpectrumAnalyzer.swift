import Accelerate
import Foundation

/// FFT spectrum analyser that reads from a `SampleRing`. Runs on the UI thread, never on the audio thread.
public final class SpectrumAnalyzer {
    public let fftSize: Int
    public let bandCount: Int
    public private(set) var bandsDB: [Float]
    public private(set) var peaksDB: [Float]
    public private(set) var bandFrequencies: [Double] = []
    public let floorDB: Float = -90

    private let log2n: vDSP_Length
    private let setup: FFTSetup
    private var window: [Float]
    private var samples: [Float]
    private var real: [Float]
    private var imag: [Float]
    private var power: [Float]
    private var bandBins: [(Int, Int)] = []
    private var configuredRate: Double = 0
    private var peakHoldTime: [Double]

    public init(fftSize: Int = 4096, bandCount: Int = 48) {
        var n = 1
        while n < fftSize { n <<= 1 }
        self.fftSize = n
        self.bandCount = bandCount
        log2n = vDSP_Length(log2(Double(n)))
        setup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))!
        window = [Float](repeating: 0, count: n)
        vDSP_hann_window(&window, vDSP_Length(n), Int32(vDSP_HANN_DENORM))
        samples = [Float](repeating: 0, count: n)
        real = [Float](repeating: 0, count: n / 2)
        imag = [Float](repeating: 0, count: n / 2)
        power = [Float](repeating: 0, count: n / 2)
        bandsDB = [Float](repeating: -90, count: bandCount)
        peaksDB = [Float](repeating: -90, count: bandCount)
        peakHoldTime = [Double](repeating: 0, count: bandCount)
    }

    deinit { vDSP_destroy_fftsetup(setup) }

    private func configure(sampleRate: Double) {
        configuredRate = sampleRate
        let freqs = FrequencyResponse.logFrequencies(count: bandCount + 1, from: 20, to: min(20000, sampleRate / 2))
        let binHz = sampleRate / Double(fftSize)
        bandBins = (0..<bandCount).map { i in
            let lo = max(1, Int((freqs[i] / binHz).rounded(.down)))
            let hi = max(lo, min(fftSize / 2 - 1, Int((freqs[i + 1] / binHz).rounded(.down))))
            return (lo, hi)
        }
        bandFrequencies = (0..<bandCount).map { sqrt(freqs[$0] * freqs[$0 + 1]) }
    }

    /// Instantaneous (unsmoothed) spectrum in dBFS — a full-scale sine reads ≈ 0 dB.
    public func instantaneousBands(from ring: SampleRing, sampleRate: Double) -> [Float] {
        if sampleRate != configuredRate { configure(sampleRate: sampleRate) }
        samples.withUnsafeMutableBufferPointer { ring.copyLatest(fftSize, into: $0.baseAddress!) }
        vDSP_vmul(samples, 1, window, 1, &samples, 1, vDSP_Length(fftSize))
        let half = fftSize / 2
        real.withUnsafeMutableBufferPointer { rp in
            imag.withUnsafeMutableBufferPointer { ip in
                var split = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
                samples.withUnsafeBufferPointer { sp in
                    sp.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: half) {
                        vDSP_ctoz($0, 2, &split, 1, vDSP_Length(half))
                    }
                }
                vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                vDSP_zvmags(&split, 1, &power, 1, vDSP_Length(half))
            }
        }
        // zrip output is scaled by 2; Hann window coherent gain is 0.5 → amplitude = |X| / (N/2) / 0.5 / 2.
        let scale: Float = 1 / Float(fftSize / 2) / 0.5 / 2
        var out = [Float](repeating: floorDB, count: bandCount)
        for b in 0..<bandCount {
            let (lo, hi) = bandBins[b]
            var m: Float = 0
            for k in lo...hi { m = max(m, power[k]) }
            let amp = m.squareRoot() * scale
            out[b] = max(floorDB, 20 * log10(max(amp, 1e-9)))
        }
        return out
    }

    /// Smoothed spectrum with fast attack, gravity decay, and peak-hold markers.
    @discardableResult
    public func update(from ring: SampleRing, sampleRate: Double, deltaTime: Double) -> [Float] {
        let instant = instantaneousBands(from: ring, sampleRate: sampleRate)
        let fall = Float(36 * deltaTime) // dB per frame
        let now = CFAbsoluteTimeGetCurrent()
        for b in 0..<bandCount {
            let v = instant[b]
            bandsDB[b] = v > bandsDB[b] ? bandsDB[b] + (v - bandsDB[b]) * 0.7 : max(v, bandsDB[b] - fall)
            if bandsDB[b] >= peaksDB[b] {
                peaksDB[b] = bandsDB[b]; peakHoldTime[b] = now
            } else if now - peakHoldTime[b] > 0.8 {
                peaksDB[b] = max(bandsDB[b], peaksDB[b] - Float(18 * deltaTime))
            }
        }
        return bandsDB
    }
}
