import Foundation
import XM5DSP

/// Translates a user-facing preset into the fixed slot layout the real-time processor expects.
///
/// Slot layout (stable, so moving a control never reshuffles filters):
///   0      subsonic guard (2nd-order high-pass, 18 Hz) — engaged only while Clear Bass boosts
///   1      Clear Bass low shelf (105 Hz, Q 0.65)
///   2…     graphic (10 peaking) or parametric (≤ 20) bands
public enum DSPCompiler {
    public static let clearBassFrequency = 105.0
    public static let clearBassQ = 0.65
    public static let subsonicFrequency = 18.0

    public static func filters(for preset: EQPreset) -> [FilterSpec] {
        var out: [FilterSpec] = []
        out.append(FilterSpec(type: .highPass, enabled: preset.clearBassDB > 0.05, frequency: subsonicFrequency, q: 0.6))
        out.append(FilterSpec(type: .lowShelf, enabled: abs(preset.clearBassDB) > 0.01,
                              frequency: clearBassFrequency, gainDB: preset.clearBassDB, q: clearBassQ))
        switch preset.mode {
        case .graphic:
            for (i, f) in EQPreset.graphicFrequencies.enumerated() {
                let g = i < preset.graphicGains.count ? preset.graphicGains[i] : 0
                out.append(FilterSpec(type: .peaking, enabled: abs(g) > 0.001, frequency: f, gainDB: g, q: EQPreset.graphicQ))
            }
        case .parametric:
            for b in preset.parametricBands.prefix(EQPreset.maxParametricBands) { out.append(b.spec) }
        }
        return out
    }

    /// Preamp actually applied: user preamp minus the curve's peak boost when auto headroom is on.
    public static func effectivePreamp(for preset: EQPreset, autoHeadroom: Bool, sampleRate: Double) -> Double {
        guard autoHeadroom else { return preset.preampDB }
        let peak = FrequencyResponse.maxGainDB(filters: filters(for: preset), sampleRate: sampleRate)
        return preset.preampDB - max(0, peak)
    }

    public static func parameters(for preset: EQPreset, settings: AppSettings, sampleRate: Double,
                                  generator: GeneratorSettings) -> DSPParameters {
        var p = DSPParameters()
        p.filters = filters(for: preset)
        p.preampDB = effectivePreamp(for: preset, autoHeadroom: settings.autoHeadroom, sampleRate: sampleRate)
        p.bypass = !settings.eqEnabled
        p.limiterEnabled = settings.limiterEnabled
        p.generator = generator
        return p
    }
}
