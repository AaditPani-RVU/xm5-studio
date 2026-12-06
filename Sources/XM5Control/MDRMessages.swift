import Foundation

// Payload-level messages of Sony's V2 "MDR" protocol (the family the WH-1000XM5 belongs to).
// Command numbers and field layouts come from the open-source SonyHeadphonesClient (libmdr).

public enum NoiseMode: String, CaseIterable, Identifiable, Sendable {
    case noiseCancelling, ambient, off
    public var id: String { rawValue }
}

/// Which NC/ambient parameter block a given headphone model speaks. Probed at connect time.
public enum NoiseVariant: UInt8, CaseIterable, Sendable {
    /// NC on/off + NC/ambient switch + ambient level (WH-1000XM5 family, WF-1000XM5).
    case dualSwitch = 0x17
    /// Same, plus adaptive-ambient fields.
    case dualSwitchAdaptive = 0x19
    /// Ambient level only (no noise cancelling).
    case ambientOnly = 0x22

    var payloadLength: Int {
        switch self {
        case .dualSwitch: 7
        case .dualSwitchAdaptive: 9
        case .ambientOnly: 6
        }
    }
}

public struct NoiseControlSettings: Equatable, Sendable {
    public static let ambientLevelRange = 1...20

    public var mode: NoiseMode = .off
    /// 1…20, only meaningful in `.ambient`.
    public var ambientLevel: Int = 10
    /// Ambient pass-through tuned for voices.
    public var voiceFocus: Bool = false
    // Remembered so a write doesn't clobber fields the UI doesn't expose.
    var wireMode: UInt8 = 0        // last NC(0)/ambient(1) switch position
    var adaptiveFlag: UInt8 = 0    // dualSwitchAdaptive only
    var adaptiveSensitivity: UInt8 = 0

    public init(mode: NoiseMode = .off, ambientLevel: Int = 10, voiceFocus: Bool = false) {
        self.mode = mode
        self.ambientLevel = ambientLevel
        self.voiceFocus = voiceFocus
    }
}

public enum ChargingState: Sendable, Equatable {
    case notCharging, charging, charged, unknown
}

public struct BatteryStatus: Equatable, Sendable {
    public var percent: Int
    public var charging: ChargingState
}

public enum MDRMessage: Equatable, Sendable {
    case protocolInfo(version: UInt32)
    /// `changing` is true while the headphones report the value is still being adjusted (slider drag).
    case noiseControl(NoiseVariant, NoiseControlSettings, changing: Bool)
    case battery(BatteryStatus)
    case other(command: UInt8)
}

public enum MDRCommand {
    // Request opcodes.
    static let getProtocolInfo: UInt8 = 0x00
    static let retProtocolInfo: UInt8 = 0x01
    static let getCapabilityInfo: UInt8 = 0x02
    static let getSupportFunction: UInt8 = 0x06
    static let getPowerStatus: UInt8 = 0x22
    static let retPowerStatus: UInt8 = 0x23
    static let ntfyPowerStatus: UInt8 = 0x25
    static let getNoiseParam: UInt8 = 0x66
    static let retNoiseParam: UInt8 = 0x67
    static let setNoiseParam: UInt8 = 0x68
    static let ntfyNoiseParam: UInt8 = 0x69

    public static func protocolInfoRequest() -> [UInt8] { [getProtocolInfo, 0x00] }
    public static func capabilityRequest() -> [UInt8] { [getCapabilityInfo, 0x00] }
    public static func supportFunctionRequest() -> [UInt8] { [getSupportFunction, 0x00] }
    public static func batteryRequest() -> [UInt8] { [getPowerStatus, 0x00] }
    public static func noiseControlRequest(_ variant: NoiseVariant) -> [UInt8] { [getNoiseParam, variant.rawValue] }

    /// Builds the SET payload. `changing` marks a value still being dragged (the headphones apply it live
    /// and expect a final `changing: false` to commit).
    public static func setNoiseControl(_ s: NoiseControlSettings, variant: NoiseVariant, changing: Bool) -> [UInt8] {
        let status: UInt8 = changing ? 0x00 : 0x01
        let total: UInt8 = s.mode == .off ? 0 : 1
        let level = UInt8(min(max(s.ambientLevel, NoiseControlSettings.ambientLevelRange.lowerBound),
                               NoiseControlSettings.ambientLevelRange.upperBound))
        let voice: UInt8 = s.voiceFocus ? 1 : 0
        let mode: UInt8
        switch s.mode {
        case .noiseCancelling: mode = 0
        case .ambient: mode = 1
        case .off: mode = s.wireMode   // keep the switch where it was
        }
        var p: [UInt8] = [setNoiseParam, variant.rawValue, status, total]
        switch variant {
        case .dualSwitch:
            p += [mode, voice, level]
        case .dualSwitchAdaptive:
            p += [mode, voice, level, s.adaptiveFlag, s.adaptiveSensitivity]
        case .ambientOnly:
            p += [voice, level]
        }
        return p
    }

    public static func parse(_ payload: [UInt8]) -> MDRMessage? {
        guard let cmd = payload.first else { return nil }
        switch cmd {
        case retProtocolInfo:
            guard payload.count >= 6 else { return nil }
            let v = UInt32(payload[2]) << 24 | UInt32(payload[3]) << 16 | UInt32(payload[4]) << 8 | UInt32(payload[5])
            return .protocolInfo(version: v)

        case retNoiseParam, ntfyNoiseParam:
            guard payload.count >= 2, let variant = NoiseVariant(rawValue: payload[1]), payload.count >= variant.payloadLength else { return nil }
            let changing = payload[2] == 0x00
            let total = payload[3] != 0
            var s = NoiseControlSettings()
            switch variant {
            case .dualSwitch, .dualSwitchAdaptive:
                s.wireMode = payload[4]
                s.voiceFocus = payload[5] == 1
                s.ambientLevel = clampLevel(Int(payload[6]))
                if variant == .dualSwitchAdaptive {
                    s.adaptiveFlag = payload[7]
                    s.adaptiveSensitivity = payload[8]
                }
                s.mode = !total ? .off : (payload[4] == 0 ? .noiseCancelling : .ambient)
            case .ambientOnly:
                s.voiceFocus = payload[4] == 1
                s.ambientLevel = clampLevel(Int(payload[5]))
                s.wireMode = 1
                s.mode = total ? .ambient : .off
            }
            return .noiseControl(variant, s, changing: changing)

        case retPowerStatus, ntfyPowerStatus:
            // Only the single-battery form (headband headphones). Earbud L/R forms are ignored.
            guard payload.count >= 4, payload[1] == 0x00 else { return .other(command: cmd) }
            let charging: ChargingState = switch payload[3] {
            case 0: .notCharging
            case 1: .charging
            case 3: .charged
            default: .unknown
            }
            return .battery(BatteryStatus(percent: min(Int(payload[2]), 100), charging: charging))

        default:
            return .other(command: cmd)
        }
    }

    private static func clampLevel(_ v: Int) -> Int {
        min(max(v, NoiseControlSettings.ambientLevelRange.lowerBound), NoiseControlSettings.ambientLevelRange.upperBound)
    }
}
