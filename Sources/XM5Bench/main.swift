import Foundation
import XM5Core
import XM5DSP
import XM5Audio

if CommandLine.arguments.contains("devices") {
    for d in AudioDeviceManager().outputDevices() {
        print("\(d.isDefaultOutput ? "*" : " ") \(d.displayName) | uid=\(d.uid) | \(d.transport.displayName) | \(Int(d.sampleRate)) Hz | \(d.outputChannels) ch | jack=\(d.isHeadphoneJack) xm5name=\(d.nameSuggestsXM5)")
    }
    print("capture permission (terminal):", CapturePermission.current())
    exit(0)
}

// Offline benchmark: runs the full DSP chain (worst case: 2 + 20 parametric bands, limiter,
// generator) over generated pink noise and reports the CPU cost relative to real time.

let sampleRate = 48000.0
let proc = DSPProcessor(sampleRate: sampleRate)
var preset = EQPreset(name: "bench", mode: .parametric, clearBassDB: 4)
preset.parametricBands = (0..<EQPreset.maxParametricBands).map {
    ParametricBand(type: FilterType.allCases[$0 % FilterType.allCases.count],
                   frequency: 30 * pow(1.35, Double($0)), gainDB: 6, q: 2)
}
var settings = AppSettings()
var gen = GeneratorSettings(); gen.enabled = true; gen.waveform = .pinkNoise
proc.setParameters(DSPCompiler.parameters(for: preset, settings: settings, sampleRate: sampleRate, generator: gen))

for buffer in [128, 256, 512, 1024] {
    var l = [Float](repeating: 0, count: buffer), r = l
    let seconds = 30.0
    let iterations = Int(seconds * sampleRate) / buffer
    var worst = 0.0
    let start = DispatchTime.now().uptimeNanoseconds
    for _ in 0..<iterations {
        for i in 0..<buffer { l[i] = 0; r[i] = 0 }
        let t0 = DispatchTime.now().uptimeNanoseconds
        l.withUnsafeMutableBufferPointer { lp in r.withUnsafeMutableBufferPointer { rp in
            proc.process(left: lp.baseAddress!, right: rp.baseAddress!, frames: buffer)
        } }
        worst = max(worst, Double(DispatchTime.now().uptimeNanoseconds - t0))
    }
    let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9
    let period = Double(buffer) / sampleRate * 1e9
    print(String(format: "buffer %4d: %.0fx real time, mean load %.3f%%, worst buffer %.2f%% of its %.2f ms budget",
                 buffer, seconds / elapsed, elapsed / seconds * 100, worst / period * 100, period / 1e6))
}
