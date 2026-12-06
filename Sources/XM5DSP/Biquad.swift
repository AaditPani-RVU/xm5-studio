import Foundation

/// Filter topologies supported by the EQ. Coefficients follow Robert Bristow-Johnson's
/// "Audio EQ Cookbook" (bilinear transform with frequency pre-warping).
public enum FilterType: String, Codable, CaseIterable, Sendable, Identifiable {
    case peaking, lowShelf, highShelf, lowPass, highPass, notch

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .peaking: "Peaking"
        case .lowShelf: "Low Shelf"
        case .highShelf: "High Shelf"
        case .lowPass: "Low Pass"
        case .highPass: "High Pass"
        case .notch: "Notch"
        }
    }

    public var shortName: String {
        switch self {
        case .peaking: "PK"
        case .lowShelf: "LS"
        case .highShelf: "HS"
        case .lowPass: "LP"
        case .highPass: "HP"
        case .notch: "NT"
        }
    }

    /// Whether the gain parameter affects this filter type.
    public var usesGain: Bool { self == .peaking || self == .lowShelf || self == .highShelf }
}

/// A plain-old-data description of one filter stage. Trivially copyable so the
/// real-time thread can copy it without allocation or reference counting.
public struct FilterSpec: Equatable, Sendable {
    public var type: FilterType
    public var enabled: Bool
    public var frequency: Double
    public var gainDB: Double
    public var q: Double

    public init(type: FilterType, enabled: Bool = true, frequency: Double, gainDB: Double = 0, q: Double = 0.707) {
        self.type = type
        self.enabled = enabled
        self.frequency = frequency
        self.gainDB = gainDB
        self.q = q
    }

    public static let identity = FilterSpec(type: .peaking, enabled: false, frequency: 1000, gainDB: 0, q: 0.707)
}

/// Normalised second-order section coefficients (a0 == 1).
public struct BiquadCoefficients: Equatable, Sendable {
    public var b0: Double, b1: Double, b2: Double, a1: Double, a2: Double

    public init(b0: Double, b1: Double, b2: Double, a1: Double, a2: Double) {
        self.b0 = b0; self.b1 = b1; self.b2 = b2; self.a1 = a1; self.a2 = a2
    }

    public static let passthrough = BiquadCoefficients(b0: 1, b1: 0, b2: 0, a1: 0, a2: 0)

    public static let minFrequency = 10.0
    public static let qRange = 0.1...30.0

    /// Designs a biquad. Inputs are clamped to a numerically safe range, so the result is always stable.
    public static func design(_ type: FilterType, frequency: Double, gainDB: Double, q: Double, sampleRate: Double) -> BiquadCoefficients {
        guard sampleRate > 0 else { return .passthrough }
        let f = min(max(frequency, minFrequency), sampleRate * 0.49)
        let qq = min(max(q, qRange.lowerBound), qRange.upperBound)
        let g = min(max(gainDB, -30), 30)
        let w0 = 2 * Double.pi * f / sampleRate
        let cosw = cos(w0), sinw = sin(w0)
        let alpha = sinw / (2 * qq)
        let A = pow(10, g / 40)

        var b0 = 1.0, b1 = 0.0, b2 = 0.0, a0 = 1.0, a1 = 0.0, a2 = 0.0
        switch type {
        case .peaking:
            b0 = 1 + alpha * A; b1 = -2 * cosw; b2 = 1 - alpha * A
            a0 = 1 + alpha / A; a1 = -2 * cosw; a2 = 1 - alpha / A
        case .lowShelf:
            let s = 2 * sqrt(A) * alpha
            b0 = A * ((A + 1) - (A - 1) * cosw + s)
            b1 = 2 * A * ((A - 1) - (A + 1) * cosw)
            b2 = A * ((A + 1) - (A - 1) * cosw - s)
            a0 = (A + 1) + (A - 1) * cosw + s
            a1 = -2 * ((A - 1) + (A + 1) * cosw)
            a2 = (A + 1) + (A - 1) * cosw - s
        case .highShelf:
            let s = 2 * sqrt(A) * alpha
            b0 = A * ((A + 1) + (A - 1) * cosw + s)
            b1 = -2 * A * ((A - 1) + (A + 1) * cosw)
            b2 = A * ((A + 1) + (A - 1) * cosw - s)
            a0 = (A + 1) - (A - 1) * cosw + s
            a1 = 2 * ((A - 1) - (A + 1) * cosw)
            a2 = (A + 1) - (A - 1) * cosw - s
        case .lowPass:
            b0 = (1 - cosw) / 2; b1 = 1 - cosw; b2 = (1 - cosw) / 2
            a0 = 1 + alpha; a1 = -2 * cosw; a2 = 1 - alpha
        case .highPass:
            b0 = (1 + cosw) / 2; b1 = -(1 + cosw); b2 = (1 + cosw) / 2
            a0 = 1 + alpha; a1 = -2 * cosw; a2 = 1 - alpha
        case .notch:
            b0 = 1; b1 = -2 * cosw; b2 = 1
            a0 = 1 + alpha; a1 = -2 * cosw; a2 = 1 - alpha
        }
        return BiquadCoefficients(b0: b0 / a0, b1: b1 / a0, b2: b2 / a0, a1: a1 / a0, a2: a2 / a0)
    }

    public static func design(_ spec: FilterSpec, sampleRate: Double) -> BiquadCoefficients {
        design(spec.type, frequency: spec.frequency, gainDB: spec.gainDB, q: spec.q, sampleRate: sampleRate)
    }

    /// Both poles strictly inside the unit circle (Jury stability triangle).
    public var isStable: Bool { abs(a2) < 1 && abs(a1) < 1 + a2 }

    /// |H(e^jw)| evaluated analytically.
    public func magnitude(atFrequency f: Double, sampleRate: Double) -> Double {
        let w = 2 * Double.pi * f / sampleRate
        let c1 = cos(w), s1 = sin(w), c2 = cos(2 * w), s2 = sin(2 * w)
        let nr = b0 + b1 * c1 + b2 * c2, ni = -(b1 * s1 + b2 * s2)
        let dr = 1 + a1 * c1 + a2 * c2, di = -(a1 * s1 + a2 * s2)
        let den = dr * dr + di * di
        guard den > 0 else { return 0 }
        return sqrt((nr * nr + ni * ni) / den)
    }

    public func magnitudeDB(atFrequency f: Double, sampleRate: Double) -> Double {
        20 * log10(max(magnitude(atFrequency: f, sampleRate: sampleRate), 1e-12))
    }
}

/// Analytic frequency-response helpers used by the UI and by tests.
public enum FrequencyResponse {
    public static func logFrequencies(count: Int, from lo: Double = 20, to hi: Double = 20000) -> [Double] {
        guard count > 1 else { return [lo] }
        let l = log10(lo), h = log10(hi)
        return (0..<count).map { pow(10, l + (h - l) * Double($0) / Double(count - 1)) }
    }

    /// Summed response in dB of all enabled filters (excludes preamp).
    public static func responseDB(filters: [FilterSpec], sampleRate: Double, frequencies: [Double]) -> [Double] {
        let coefs = filters.filter(\.enabled).map { BiquadCoefficients.design($0, sampleRate: sampleRate) }
        return frequencies.map { f in coefs.reduce(0) { $0 + $1.magnitudeDB(atFrequency: f, sampleRate: sampleRate) } }
    }

    /// Highest point of the combined response — used for automatic headroom.
    public static func maxGainDB(filters: [FilterSpec], sampleRate: Double) -> Double {
        responseDB(filters: filters, sampleRate: sampleRate, frequencies: logFrequencies(count: 256, from: 10, to: min(22000, sampleRate * 0.49))).max() ?? 0
    }
}
