import Foundation
import Observation

/// A byte pipe to the headphones. The real implementation is an RFCOMM channel; tests use a simulated headphone.
/// Everything happens on the main actor.
@MainActor
public protocol MDRTransport: AnyObject {
    var onOpen: (() -> Void)? { get set }
    var onData: (([UInt8]) -> Void)? { get set }
    /// Called when the channel closes or fails to open. The string is a human-readable reason.
    var onClose: ((String) -> Void)? { get set }
    func open()
    func close()
    func send(_ bytes: [UInt8])
}

/// One live control connection to a pair of Sony headphones: framing, ACK/retry, the connect
/// handshake, and typed state for noise control and battery.
@MainActor @Observable
public final class HeadphoneSession {
    public enum State: Equatable, Sendable {
        case idle, connecting, handshaking, ready
        case failed(String)
    }

    public struct Timing: Sendable {
        public var ack: TimeInterval = 1.0
        public var maxRetries = 3
        public var protocolInfo: TimeInterval = 4.0
        public var probe: TimeInterval = 1.5
        public var settle: TimeInterval = 0.6
        public var batteryPoll: TimeInterval = 60
        public init() {}
    }

    // MARK: Observable state

    public private(set) var state: State = .idle
    public private(set) var noise: NoiseControlSettings?
    public private(set) var noiseVariant: NoiseVariant?
    /// True once every known parameter block has been probed and none answered.
    public private(set) var noiseControlUnsupported = false
    public private(set) var battery: BatteryStatus?
    public private(set) var protocolVersion: UInt32?
    /// Frames dropped for bad checksum/escaping since connecting (diagnostics).
    public private(set) var droppedFrames = 0
    /// Set by the UI while a slider is being dragged so echoes from the headphones don't fight the drag.
    public var suppressNoiseNotifications = false

    // MARK: Private

    private struct Outgoing {
        enum Tag { case plain, noiseSet }
        var payload: [UInt8]
        var tag: Tag = .plain
    }

    private let transport: MDRTransport
    private let timing: Timing
    private var deframer = MDRDeframer()
    private var sendSeq: UInt8 = 0
    private var queue: [Outgoing] = []
    private var inflight: Outgoing?
    private var inflightAttempts = 0
    private var ackTask: Task<Void, Never>?
    private var stepTask: Task<Void, Never>?
    private var batteryTask: Task<Void, Never>?
    private var resyncTask: Task<Void, Never>?
    private var probeIndex = 0
    private var probing = false
    private var lastLocalNoiseSet = Date.distantPast

    public init(transport: MDRTransport, timing: Timing = Timing()) {
        self.transport = transport
        self.timing = timing
        transport.onOpen = { [weak self] in self?.transportOpened() }
        transport.onData = { [weak self] bytes in self?.received(bytes) }
        transport.onClose = { [weak self] reason in self?.transportClosed(reason) }
    }

    static let noAnswerMessage = "The headphones connected but didn't answer. Close the Sony Headphones Connect app on your phone (only one app can talk to them at a time), then try again."

    // MARK: Lifecycle

    public func connect() {
        switch state {
        case .connecting, .handshaking, .ready: return
        case .idle, .failed: break
        }
        resetSessionState()
        state = .connecting
        transport.open()
    }

    public func disconnect() {
        cancelTimers()
        queue.removeAll(); inflight = nil
        let wasActive = state != .idle
        state = .idle
        if wasActive { transport.close() }
        noise = nil; battery = nil; noiseVariant = nil
    }

    private func resetSessionState() {
        cancelTimers()
        queue.removeAll(); inflight = nil; inflightAttempts = 0
        sendSeq = 0
        deframer.reset()
        noise = nil; noiseVariant = nil; noiseControlUnsupported = false
        battery = nil; protocolVersion = nil
        probing = false; probeIndex = 0
        droppedFrames = 0
    }

    private func cancelTimers() {
        ackTask?.cancel(); stepTask?.cancel(); batteryTask?.cancel(); resyncTask?.cancel()
        ackTask = nil; stepTask = nil; batteryTask = nil; resyncTask = nil
    }

    private func fail(_ reason: String) {
        cancelTimers()
        queue.removeAll(); inflight = nil
        state = .failed(reason)
        transport.close()
    }

    // MARK: Transport events

    private func transportOpened() {
        guard state == .connecting else { return }
        state = .handshaking
        enqueue(MDRCommand.protocolInfoRequest())
        stepTask = Task { [timing] in
            try? await Task.sleep(for: .seconds(timing.protocolInfo))
            guard !Task.isCancelled else { return }
            self.fail(Self.noAnswerMessage)
        }
    }

    private func transportClosed(_ reason: String) {
        guard state != .idle else { return }
        if case .failed = state { return }
        cancelTimers()
        queue.removeAll(); inflight = nil
        state = .failed(reason)
    }

    private func received(_ bytes: [UInt8]) {
        for packet in deframer.feed(bytes) { handle(packet) }
        droppedFrames = deframer.droppedFrames
    }

    private func handle(_ p: MDRPacket) {
        if p.isAck { handleAck(p.seq); return }
        // Everything else is acknowledged immediately, with the opposite sequence bit.
        transport.send(MDRFraming.encode(MDRPacket(type: MDRPacket.DataType.ack, seq: 1 - (p.seq & 1))))
        guard p.type == MDRPacket.DataType.dataMDR, let message = MDRCommand.parse(p.payload) else { return }
        handle(message)
    }

    private func handleAck(_ seq: UInt8) {
        guard inflight != nil, seq == 1 - sendSeq else { return }   // stale or duplicate
        sendSeq = seq
        ackTask?.cancel(); ackTask = nil
        inflight = nil; inflightAttempts = 0
        pump()
    }

    // MARK: Message handling

    private func handle(_ message: MDRMessage) {
        switch message {
        case .protocolInfo(let version):
            guard state == .handshaking, protocolVersion == nil else { return }
            protocolVersion = version
            stepTask?.cancel(); stepTask = nil
            enqueue(MDRCommand.capabilityRequest())
            enqueue(MDRCommand.supportFunctionRequest())
            probing = true
            probeIndex = 0
            probeNext()

        case .noiseControl(let variant, let settings, let changing):
            if probing {
                probing = false
                stepTask?.cancel(); stepTask = nil
                noiseVariant = variant
                noise = settings
                finishHandshake()
                return
            }
            guard variant == noiseVariant, !suppressNoiseNotifications else { return }
            // Drop echoes of our own recent writes; a resync read follows to pick up the final truth.
            if hasPendingNoiseSet || Date().timeIntervalSince(lastLocalNoiseSet) < timing.settle { return }
            _ = changing
            noise = settings

        case .battery(let status):
            battery = status

        case .other:
            break
        }
    }

    private func probeNext() {
        guard probing else { return }
        guard probeIndex < NoiseVariant.allCases.count else {
            probing = false
            noiseControlUnsupported = true
            finishHandshake()
            return
        }
        let variant = NoiseVariant.allCases[probeIndex]
        enqueue(MDRCommand.noiseControlRequest(variant))
        stepTask?.cancel()
        stepTask = Task { [timing] in
            try? await Task.sleep(for: .seconds(timing.probe))
            guard !Task.isCancelled else { return }
            self.probeIndex += 1
            self.probeNext()
        }
    }

    private func finishHandshake() {
        guard state == .handshaking else { return }
        state = .ready
        enqueue(MDRCommand.batteryRequest())
        batteryTask = Task { [timing] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(timing.batteryPoll))
                guard !Task.isCancelled else { return }
                self.enqueue(MDRCommand.batteryRequest())
            }
        }
    }

    // MARK: Noise control API

    public var canControlNoise: Bool { state == .ready && noiseVariant != nil && noise != nil }

    /// Applies new settings. `changing: true` while a slider is mid-drag; send a final call with `false` on release.
    public func apply(_ settings: NoiseControlSettings, changing: Bool = false) {
        guard canControlNoise, let variant = noiseVariant else { return }
        var s = settings
        s.ambientLevel = min(max(s.ambientLevel, NoiseControlSettings.ambientLevelRange.lowerBound), NoiseControlSettings.ambientLevelRange.upperBound)
        switch s.mode {
        case .noiseCancelling: s.wireMode = 0
        case .ambient: s.wireMode = 1
        case .off: break
        }
        // Variants without noise cancelling can only be off/ambient.
        if variant == .ambientOnly, s.mode == .noiseCancelling { s.mode = .off }
        noise = s
        lastLocalNoiseSet = Date()
        enqueue(MDRCommand.setNoiseControl(s, variant: variant, changing: changing), tag: .noiseSet)
        scheduleResync()
    }

    public func setMode(_ mode: NoiseMode) {
        guard var s = noise else { return }
        s.mode = mode
        apply(s)
    }

    private var hasPendingNoiseSet: Bool {
        inflight?.tag == .noiseSet || queue.contains { $0.tag == .noiseSet }
    }

    /// After local writes settle, read the real value back in case the headphones refused or adjusted it.
    private func scheduleResync() {
        resyncTask?.cancel()
        resyncTask = Task { [timing] in
            try? await Task.sleep(for: .seconds(timing.settle + 0.3))
            guard !Task.isCancelled, let variant = self.noiseVariant, self.state == .ready else { return }
            self.enqueue(MDRCommand.noiseControlRequest(variant))
        }
    }

    // MARK: Outgoing queue

    private func enqueue(_ payload: [UInt8], tag: Outgoing.Tag = .plain) {
        if tag == .noiseSet, let i = queue.lastIndex(where: { $0.tag == .noiseSet }) {
            queue[i].payload = payload   // latest wins; never flood the headphones during a drag
        } else {
            queue.append(Outgoing(payload: payload, tag: tag))
        }
        pump()
    }

    private func pump() {
        guard inflight == nil, !queue.isEmpty else { return }
        switch state {
        case .handshaking, .ready: break
        default: return
        }
        inflight = queue.removeFirst()
        inflightAttempts = 0
        transmitInflight()
    }

    private func transmitInflight() {
        guard let out = inflight else { return }
        transport.send(MDRFraming.encode(MDRPacket(type: MDRPacket.DataType.dataMDR, seq: sendSeq, payload: out.payload)))
        inflightAttempts += 1
        ackTask?.cancel()
        let attempt = inflightAttempts
        ackTask = Task { [timing] in
            try? await Task.sleep(for: .seconds(timing.ack))
            guard !Task.isCancelled, self.inflight != nil, self.inflightAttempts == attempt else { return }
            if attempt > timing.maxRetries {
                // Before the handshake completes this almost always means another app owns the link.
                self.fail(self.state == .handshaking ? Self.noAnswerMessage : "The headphones stopped responding.")
            } else {
                self.transmitInflight()
            }
        }
    }
}
