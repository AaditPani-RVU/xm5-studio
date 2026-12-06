import Foundation

/// A scripted pair of headphones that speaks the same protocol over an in-memory "link".
/// Used by the tests and by `XM5Studio --snapshot` to render the connected UI without hardware.
@MainActor
public final class SimulatedHeadphones: MDRTransport {
    public var onOpen: (() -> Void)?
    public var onData: (([UInt8]) -> Void)?
    public var onClose: ((String) -> Void)?

    /// Which parameter block this "model" supports; nil = no noise control.
    public var supportedVariant: NoiseVariant? = .dualSwitch
    /// When true the device never answers anything (e.g. another app owns the link).
    public var silent = false
    public var batteryPercent: UInt8 = 87
    public var state = NoiseControlSettings(mode: .noiseCancelling, ambientLevel: 8, voiceFocus: false)
    public private(set) var received: [[UInt8]] = []

    private var deframer = MDRDeframer()
    private var seq: UInt8 = 0

    public init() {}

    public func open() {
        DispatchQueue.main.async { MainActor.assumeIsolated { self.onOpen?() } }
    }

    public func close() {}

    /// Delivers after a few ms, like a real radio link (a synchronous fake can never build a backlog).
    public func send(_ bytes: [UInt8]) {
        for p in deframer.feed(bytes) {
            if p.isAck || silent { continue }
            received.append(p.payload)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.004) {
                MainActor.assumeIsolated {
                    // ACK with the opposite sequence bit, then the answer.
                    self.onData?(MDRFraming.encode(MDRPacket(type: MDRPacket.DataType.ack, seq: 1 - p.seq)))
                    self.respond(to: p.payload)
                }
            }
        }
    }

    /// Simulates the user pressing the NC button on the ear cup.
    public func pushState(_ s: NoiseControlSettings) {
        state = s
        guard let v = supportedVariant else { return }
        reply(noisePayload(cmd: MDRCommand.ntfyNoiseParam, v))
    }

    /// Simulates the Bluetooth link dropping.
    public func drop() { onClose?("The headphones disconnected.") }

    private func reply(_ payload: [UInt8]) {
        onData?(MDRFraming.encode(MDRPacket(type: MDRPacket.DataType.dataMDR, seq: seq, payload: payload)))
        seq = 1 - seq
    }

    private func respond(to p: [UInt8]) {
        switch p.first {
        case MDRCommand.getProtocolInfo:
            reply([MDRCommand.retProtocolInfo, 0x00, 0x03, 0x00, 0x30, 0x18, 0x00, 0x00])   // same layout as a captured packet
        case MDRCommand.getNoiseParam:
            guard let v = supportedVariant, p.count > 1, p[1] == v.rawValue else { return }
            reply(noisePayload(cmd: MDRCommand.retNoiseParam, v))
        case MDRCommand.setNoiseParam:
            guard let v = supportedVariant, p.count >= v.payloadLength, p[1] == v.rawValue else { return }
            state.mode = p[3] == 0 ? .off : (p[4] == 0 ? .noiseCancelling : .ambient)
            state.voiceFocus = p[5] == 1
            state.ambientLevel = Int(p[6])
            reply(noisePayload(cmd: MDRCommand.ntfyNoiseParam, v))
        case MDRCommand.getPowerStatus:
            reply([MDRCommand.retPowerStatus, 0x00, batteryPercent, 0x00])
        default:
            break
        }
    }

    private func noisePayload(cmd: UInt8, _ v: NoiseVariant) -> [UInt8] {
        let total: UInt8 = state.mode == .off ? 0 : 1
        let sw: UInt8 = state.mode == .ambient ? 1 : 0
        let voice: UInt8 = state.voiceFocus ? 1 : 0
        let level = UInt8(state.ambientLevel)
        switch v {
        case .dualSwitch: return [cmd, v.rawValue, 1, total, sw, voice, level]
        case .dualSwitchAdaptive: return [cmd, v.rawValue, 1, total, sw, voice, level, 0, 0]
        case .ambientOnly: return [cmd, v.rawValue, 1, total, voice, level]
        }
    }
}
