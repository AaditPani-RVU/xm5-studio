import Foundation
import XM5DSP

public enum EQMode: String, Codable, CaseIterable, Sendable, Identifiable {
    case graphic, parametric
    public var id: String { rawValue }
    public var displayName: String { self == .graphic ? "Graphic · 10 band" : "Parametric" }
}

public struct ParametricBand: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var enabled: Bool
    public var type: FilterType
    public var frequency: Double
    public var gainDB: Double
    public var q: Double

    public init(id: UUID = UUID(), enabled: Bool = true, type: FilterType, frequency: Double, gainDB: Double = 0, q: Double = 0.707) {
        self.id = id; self.enabled = enabled; self.type = type
        self.frequency = frequency; self.gainDB = gainDB; self.q = q
    }

    public var spec: FilterSpec { FilterSpec(type: type, enabled: enabled, frequency: frequency, gainDB: gainDB, q: q) }
}

public struct EQPreset: Codable, Hashable, Identifiable, Sendable {
    public static let graphicFrequencies: [Double] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    public static let graphicQ = 1.41          // ≈ one-octave bandwidth
    public static let gainRange = -12.0...12.0
    public static let preampRange = -18.0...6.0
    public static let clearBassRange = -10.0...10.0
    public static let maxParametricBands = 20

    public var id: UUID
    public var name: String
    public var isBuiltIn: Bool
    public var mode: EQMode
    public var graphicGains: [Double]
    public var parametricBands: [ParametricBand]
    public var preampDB: Double
    public var clearBassDB: Double
    public var notes: String

    public init(id: UUID = UUID(), name: String, isBuiltIn: Bool = false, mode: EQMode = .graphic,
                graphicGains: [Double] = Array(repeating: 0, count: 10),
                parametricBands: [ParametricBand] = EQPreset.defaultParametricBands(),
                preampDB: Double = 0, clearBassDB: Double = 0, notes: String = "") {
        self.id = id; self.name = name; self.isBuiltIn = isBuiltIn; self.mode = mode
        self.graphicGains = graphicGains; self.parametricBands = parametricBands
        self.preampDB = preampDB; self.clearBassDB = clearBassDB; self.notes = notes
    }

    public static func defaultParametricBands() -> [ParametricBand] {
        [
            ParametricBand(type: .lowShelf, frequency: 105, q: 0.71),
            ParametricBand(type: .peaking, frequency: 250, q: 1.0),
            ParametricBand(type: .peaking, frequency: 1000, q: 1.0),
            ParametricBand(type: .peaking, frequency: 3500, q: 1.4),
            ParametricBand(type: .highShelf, frequency: 10000, q: 0.71),
        ]
    }

    /// Same sound, different identity — used for duplicate / save-as.
    public func copy(named newName: String) -> EQPreset {
        var p = self
        p.id = UUID(); p.name = newName; p.isBuiltIn = false
        p.parametricBands = parametricBands.map { var b = $0; b.id = UUID(); return b }
        return p
    }

    /// True when the preset alters nothing (used for display only).
    public var isFlat: Bool {
        preampDB == 0 && clearBassDB == 0 &&
            (mode == .graphic ? graphicGains.allSatisfy { $0 == 0 }
                              : parametricBands.allSatisfy { !$0.enabled || ($0.type.usesGain && $0.gainDB == 0) })
    }
}

/// How the user has identified an output device. Assignment is always manual (or user-confirmed),
/// because macOS exposes a wired XM5 as a generic "External Headphones" device.
public enum DeviceKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case unassigned, xm5Wired, xm5Bluetooth, otherHeadphones, speakers
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .unassigned: "Unassigned"
        case .xm5Wired: "WH-1000XM5 · Wired"
        case .xm5Bluetooth: "WH-1000XM5 · Bluetooth"
        case .otherHeadphones: "Other headphones"
        case .speakers: "Speakers / other"
        }
    }
    public var isXM5: Bool { self == .xm5Wired || self == .xm5Bluetooth }
}

public struct DeviceProfile: Codable, Hashable, Sendable {
    public var deviceUID: String
    public var lastKnownName: String
    public var kind: DeviceKind
    public var presetID: UUID?

    public init(deviceUID: String, lastKnownName: String, kind: DeviceKind = .unassigned, presetID: UUID? = nil) {
        self.deviceUID = deviceUID; self.lastKnownName = lastKnownName; self.kind = kind; self.presetID = presetID
    }
}

public enum OutputSelection: Codable, Hashable, Sendable {
    case followSystemDefault
    case device(uid: String)
}

public struct AppSettings: Codable, Hashable, Sendable {
    public var eqEnabled = true
    public var systemWideEnabled = true
    public var outputSelection: OutputSelection = .followSystemDefault
    public var bufferFrames: Int = 512
    public var limiterEnabled = true
    public var autoHeadroom = true
    public var showMenuBarExtra = true
    public var analyzerShowsInput = false
    public init() {}
}

public struct PersistedState: Codable, Sendable {
    public static let currentVersion = 1
    public var version = PersistedState.currentVersion
    public var customPresets: [EQPreset] = []
    public var deviceProfiles: [DeviceProfile] = []
    public var settings = AppSettings()
    public var lastPresetID: UUID?
    public var lastDeviceUID: String?
    public init() {}
}
