import Foundation
import Testing
@testable import XM5Control

private func bytes(_ hex: String) -> [UInt8] {
    stride(from: 0, to: hex.count, by: 2).map { i in
        let s = hex.index(hex.startIndex, offsetBy: i)
        return UInt8(hex[s..<hex.index(s, offsetBy: 2)], radix: 16)!
    }
}

/// Packets captured from a real V2-protocol Sony device (WF-1000XM5, from the SonyHeadphonesClient test corpus).
private enum Captured {
    static let protocolInfo = bytes("3e0c01000000080100030030180000613c")
    static let noiseParam = bytes("3e0c010000000767170100010014a83c")
    static let ack = bytes("3e010000000000013c")
}

@Suite("MDR framing")
struct FramingTests {
    @Test func decodesCapturedPackets() {
        var d = MDRDeframer()
        let p = d.feed(Captured.protocolInfo + Captured.noiseParam + Captured.ack)
        #expect(p.count == 3)
        #expect(p[0].type == 0x0C && p[0].seq == 1 && p[0].payload.first == 0x01)
        #expect(p[1].payload == [0x67, 0x17, 0x01, 0x00, 0x01, 0x00, 0x14])
        #expect(p[2].isAck && p[2].seq == 0 && p[2].payload.isEmpty)
        #expect(d.droppedFrames == 0)
    }

    @Test func encodeReproducesCapturedBytes() {
        let p = MDRPacket(type: 0x0C, seq: 1, payload: [0x67, 0x17, 0x01, 0x00, 0x01, 0x00, 0x14])
        #expect(MDRFraming.encode(p) == Captured.noiseParam)
        #expect(MDRFraming.encode(MDRPacket(type: 1, seq: 0)) == Captured.ack)
    }

    @Test func escapesMarkerBytesInBodyAndRoundTrips() {
        let payload: [UInt8] = [0x3C, 0x3D, 0x3E, 0x00, 0xFF]
        let wire = MDRFraming.encode(MDRPacket(type: 0x0C, seq: 0, payload: payload))
        // Only the real markers may appear unescaped.
        #expect(wire.dropFirst().dropLast().allSatisfy { $0 != 0x3C && $0 != 0x3E })
        var d = MDRDeframer()
        #expect(d.feed(wire).first?.payload == payload)
    }

    @Test func reassemblesAcrossArbitraryChunks() {
        var d = MDRDeframer()
        let all = Captured.noiseParam + Captured.ack
        var out: [MDRPacket] = []
        for b in all { out += d.feed([b]) }
        #expect(out.count == 2)
    }

    @Test func dropsCorruptFramesAndResyncs() {
        var d = MDRDeframer()
        var bad = Captured.noiseParam
        bad[8] ^= 0x55   // corrupt the size byte area / checksum
        let out = d.feed([0x00, 0x13] + bad + Captured.ack)
        #expect(out.count == 1 && out[0].isAck)
        #expect(d.droppedFrames == 1)
    }

    @Test func truncatedFrameFollowedByNewFrameRecovers() {
        var d = MDRDeframer()
        let out = d.feed(Array(Captured.noiseParam.prefix(6)) + Captured.ack)
        #expect(out.count == 1 && out[0].isAck)
    }
}

@Suite("MDR messages")
struct MessageTests {
    @Test func parsesCapturedNoiseState() {
        var d = MDRDeframer()
        let payload = d.feed(Captured.noiseParam)[0].payload
        guard case .noiseControl(let v, let s, let changing)? = MDRCommand.parse(payload) else { Issue.record("not noise"); return }
        #expect(v == .dualSwitch)
        #expect(!changing)
        #expect(s.mode == .off)            // total effect = 0
        #expect(s.ambientLevel == 20)
        #expect(!s.voiceFocus)
    }

    @Test func parsesModes() {
        func mode(_ total: UInt8, _ sw: UInt8) -> NoiseMode? {
            guard case .noiseControl(_, let s, _)? = MDRCommand.parse([0x69, 0x17, 1, total, sw, 0, 5]) else { return nil }
            return s.mode
        }
        #expect(mode(1, 0) == .noiseCancelling)
        #expect(mode(1, 1) == .ambient)
        #expect(mode(0, 0) == .off)
    }

    @Test func buildsSetCommands() {
        var s = NoiseControlSettings(mode: .ambient, ambientLevel: 12, voiceFocus: true)
        #expect(MDRCommand.setNoiseControl(s, variant: .dualSwitch, changing: false) == [0x68, 0x17, 0x01, 0x01, 0x01, 0x01, 0x0C])
        #expect(MDRCommand.setNoiseControl(s, variant: .dualSwitch, changing: true)[2] == 0x00)
        s.mode = .noiseCancelling; s.voiceFocus = false
        #expect(MDRCommand.setNoiseControl(s, variant: .dualSwitch, changing: false) == [0x68, 0x17, 0x01, 0x01, 0x00, 0x00, 0x0C])
        s.mode = .off
        #expect(MDRCommand.setNoiseControl(s, variant: .dualSwitch, changing: false)[3] == 0x00)
        s.ambientLevel = 99
        #expect(MDRCommand.setNoiseControl(s, variant: .dualSwitch, changing: false).last == 20)
        s.ambientLevel = 0
        #expect(MDRCommand.setNoiseControl(s, variant: .dualSwitch, changing: false).last == 1)
        #expect(MDRCommand.setNoiseControl(s, variant: .dualSwitchAdaptive, changing: false).count == 9)
        #expect(MDRCommand.setNoiseControl(s, variant: .ambientOnly, changing: false).count == 6)
    }

    @Test func parsesBattery() {
        #expect(MDRCommand.parse([0x23, 0x00, 0x57, 0x01]) == .battery(BatteryStatus(percent: 87, charging: .charging)))
        #expect(MDRCommand.parse([0x25, 0x00, 0x64, 0x03]) == .battery(BatteryStatus(percent: 100, charging: .charged)))
    }

    @Test func malformedPayloadsAreRejected() {
        #expect(MDRCommand.parse([]) == nil)
        #expect(MDRCommand.parse([0x67]) == nil)
        #expect(MDRCommand.parse([0x67, 0x17, 1, 1]) == nil)   // too short
    }
}

@MainActor
private func waitFor(_ timeout: TimeInterval = 3, _ cond: () -> Bool) async -> Bool {
    let end = Date().addingTimeInterval(timeout)
    while Date() < end {
        if cond() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return cond()
}

private func fastTiming() -> HeadphoneSession.Timing {
    var t = HeadphoneSession.Timing()
    t.ack = 0.08; t.maxRetries = 2; t.protocolInfo = 0.5; t.probe = 0.15; t.settle = 0.1; t.batteryPoll = 60
    return t
}

@Suite("Headphone session")
@MainActor
struct SessionTests {
    @Test func handshakeReadsNoiseControlAndBattery() async {
        let hp = SimulatedHeadphones()
        let s = HeadphoneSession(transport: hp, timing: fastTiming())
        s.connect()
        #expect(await waitFor { s.state == .ready && s.battery != nil })
        #expect(s.noiseVariant == .dualSwitch)
        #expect(s.noise?.mode == .noiseCancelling)
        #expect(s.noise?.ambientLevel == 8)
        #expect(s.battery == BatteryStatus(percent: 87, charging: .notCharging))
        #expect(s.protocolVersion == 0x03003018)
        // Handshake order: protocol info first.
        #expect(hp.received.first == [0x00, 0x00])
    }

    @Test func probesFallbackVariants() async {
        let hp = SimulatedHeadphones()
        hp.supportedVariant = .dualSwitchAdaptive
        let s = HeadphoneSession(transport: hp, timing: fastTiming())
        s.connect()
        #expect(await waitFor { s.state == .ready })
        #expect(s.noiseVariant == .dualSwitchAdaptive)
    }

    @Test func deviceWithoutNoiseControlStillConnects() async {
        let hp = SimulatedHeadphones()
        hp.supportedVariant = nil
        let s = HeadphoneSession(transport: hp, timing: fastTiming())
        s.connect()
        #expect(await waitFor(5) { s.state == .ready })
        #expect(s.noiseControlUnsupported)
        #expect(!s.canControlNoise)
    }

    @Test func settingModeSendsCommandAndSettles() async {
        let hp = SimulatedHeadphones()
        let s = HeadphoneSession(transport: hp, timing: fastTiming())
        s.connect()
        #expect(await waitFor { s.canControlNoise })
        s.setMode(.ambient)
        #expect(s.noise?.mode == .ambient)    // optimistic
        #expect(await waitFor { hp.state.mode == .ambient })
        #expect(hp.received.contains([0x68, 0x17, 0x01, 0x01, 0x01, 0x00, 0x08]))
        s.setMode(.off)
        #expect(await waitFor { hp.state.mode == .off })
        s.setMode(.noiseCancelling)
        #expect(await waitFor { hp.state.mode == .noiseCancelling })
        #expect(s.noise?.mode == .noiseCancelling)
    }

    @Test func rapidSliderDragIsCoalesced() async {
        let hp = SimulatedHeadphones()
        let s = HeadphoneSession(transport: hp, timing: fastTiming())
        s.connect()
        #expect(await waitFor { s.canControlNoise })
        s.setMode(.ambient)
        _ = await waitFor { hp.state.mode == .ambient }
        let before = hp.received.filter { $0.first == 0x68 }.count
        var n = s.noise!
        for level in 1...20 { n.ambientLevel = level; s.apply(n, changing: level < 20) }
        #expect(await waitFor { hp.state.ambientLevel == 20 })
        let sent = hp.received.filter { $0.first == 0x68 }.count - before
        #expect(sent < 20, "expected coalescing, sent \(sent)")
        #expect(hp.received.last(where: { $0.first == 0x68 })?[2] == 0x01)   // final write commits
    }

    @Test func buttonPressOnHeadphonesUpdatesState() async {
        let hp = SimulatedHeadphones()
        let s = HeadphoneSession(transport: hp, timing: fastTiming())
        s.connect()
        #expect(await waitFor { s.canControlNoise })
        hp.pushState(NoiseControlSettings(mode: .ambient, ambientLevel: 15, voiceFocus: true))
        #expect(await waitFor { s.noise?.mode == .ambient })
        #expect(s.noise?.ambientLevel == 15)
        #expect(s.noise?.voiceFocus == true)
    }

    @Test func silentHeadphonesFailWithGuidance() async {
        let hp = SimulatedHeadphones()
        hp.silent = true
        let s = HeadphoneSession(transport: hp, timing: fastTiming())
        s.connect()
        #expect(await waitFor { if case .failed = s.state { true } else { false } })
        if case .failed(let msg) = s.state { #expect(msg.contains("Headphones Connect")) }
    }

    @Test func linkLossIsReportedAndReconnectWorks() async {
        let hp = SimulatedHeadphones()
        let s = HeadphoneSession(transport: hp, timing: fastTiming())
        s.connect()
        #expect(await waitFor { s.state == .ready })
        hp.drop()
        #expect(s.state == .failed("The headphones disconnected."))
        s.connect()
        #expect(await waitFor { s.state == .ready })
        s.disconnect()
        #expect(s.state == .idle)
        #expect(s.noise == nil)
    }
}
