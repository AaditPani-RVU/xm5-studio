import AudioToolbox
import CoreAudio
import Darwin
import Foundation
import XM5DSP

public enum RouterMode: Equatable, Sendable {
    /// Capture every app's audio with a muted Core Audio process tap, process it, play it on the output device.
    case systemWide
    /// Drive only the output device (test generator through the DSP). Used when capture is unavailable.
    case testSignalOnly
}

public enum RouterError: Error, Equatable, Sendable, CustomStringConvertible {
    case unsupportedOS
    case deviceNotFound(String)
    case tapCreationFailed(OSStatus)
    case aggregateCreationFailed(OSStatus)
    case ioProcCreationFailed(OSStatus)
    case startFailed(OSStatus)

    public var description: String {
        switch self {
        case .unsupportedOS: "System audio capture needs macOS 14.2 or later."
        case .deviceNotFound(let uid): "Output device \(uid) is not connected."
        case .tapCreationFailed(let s): "Could not create the system audio tap (\(s.fourCC))."
        case .aggregateCreationFailed(let s): "Could not create the processing device (\(s.fourCC))."
        case .ioProcCreationFailed(let s): "Could not attach to the audio device (\(s.fourCC))."
        case .startFailed(let s): "Audio device refused to start (\(s.fourCC)). Permission may have been denied."
        }
    }
}

public struct RouterSession: Equatable, Sendable {
    public var mode: RouterMode
    public var outputUID: String
    public var outputName: String
    public var sampleRate: Double
    public var bufferFrames: Int
    /// Estimated capture → DSP → driver output latency, in frames (excluding Bluetooth codec delay).
    public var estimatedLatencyFrames: Int
    public var tapFormatDescription: String
    /// True when IO starts only once a tapped app produces audio (no callbacks while the Mac is silent).
    public var waitsForAudio: Bool
}

/// Owns the Core Audio objects for one processing session. All methods must be called from one
/// serial (non-real-time) queue; the IOProc runs on Core Audio's real-time thread.
public final class SystemAudioRouter: @unchecked Sendable {
    public let processor: DSPProcessor
    public private(set) var session: RouterSession?

    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var ioDeviceID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private var overloadListener: AudioObjectPropertyListenerBlock?
    private var aliveListener: AudioObjectPropertyListenerBlock?
    private var outputDeviceID = AudioObjectID(kAudioObjectUnknown)
    private let scratchL: UnsafeMutablePointer<Float>
    private let scratchR: UnsafeMutablePointer<Float>
    private static let scratchFrames = 8192

    /// Called on the main queue when the output device disappears mid-session.
    public var onDeviceLost: (() -> Void)?

    public init(processor: DSPProcessor) {
        self.processor = processor
        scratchL = .allocate(capacity: Self.scratchFrames); scratchL.initialize(repeating: 0, count: Self.scratchFrames)
        scratchR = .allocate(capacity: Self.scratchFrames); scratchR.initialize(repeating: 0, count: Self.scratchFrames)
    }

    deinit {
        stop()
        scratchL.deallocate(); scratchR.deallocate()
    }

    public var isRunning: Bool { procID != nil }

    // MARK: Start / stop

    /// - Parameter waitForAudio: system-wide mode only. When true, the HAL starts IO when a tapped app first
    ///   plays audio (no CPU or device wake-ups while the Mac is silent). When false, IO runs continuously,
    ///   which the test generator needs.
    public func start(outputUID: String, mode: RouterMode, bufferFrames: Int, waitForAudio: Bool = true) throws -> RouterSession {
        stop()
        guard let outID = CA.deviceID(forUID: outputUID) else { throw RouterError.deviceNotFound(outputUID) }
        outputDeviceID = outID
        let outName = CA.string(outID, kAudioObjectPropertyName) ?? outputUID
        var tapDescription = "—"

        do {
            switch mode {
            case .systemWide:
                guard #available(macOS 14.2, *) else { throw RouterError.unsupportedOS }
                let tapUID = try createTap()
                tapDescription = describeTapFormat()
                try createAggregate(outputUID: outputUID, tapUID: tapUID, autoStart: waitForAudio)
                ioDeviceID = aggregateID
            case .testSignalOnly:
                ioDeviceID = outID
            }

            CA.set(ioDeviceID, kAudioDevicePropertyBufferFrameSize, UInt32(bufferFrames))
            let rate: Float64 = CA.get(ioDeviceID, kAudioDevicePropertyNominalSampleRate, default: 48000)
            let actualBuffer = Int(CA.get(ioDeviceID, kAudioDevicePropertyBufferFrameSize, default: UInt32(bufferFrames)))
            processor.prepare(sampleRate: rate)

            try createIOProc(mode: mode)
            installListeners()

            let status = AudioDeviceStart(ioDeviceID, procID)
            guard status == noErr else { throw RouterError.startFailed(status) }

            let s = RouterSession(mode: mode, outputUID: outputUID, outputName: outName, sampleRate: rate,
                                  bufferFrames: actualBuffer,
                                  estimatedLatencyFrames: estimateLatency(bufferFrames: actualBuffer, mode: mode),
                                  tapFormatDescription: tapDescription,
                                  waitsForAudio: mode == .systemWide && waitForAudio)
            session = s
            return s
        } catch {
            stop()
            throw error
        }
    }

    public func stop() {
        if let procID {
            AudioDeviceStop(ioDeviceID, procID)
            AudioDeviceDestroyIOProcID(ioDeviceID, procID)
        }
        procID = nil
        removeListeners()
        if aggregateID != kAudioObjectUnknown {
            AudioHardwareDestroyAggregateDevice(aggregateID)
            aggregateID = AudioObjectID(kAudioObjectUnknown)
        }
        if tapID != kAudioObjectUnknown {
            if #available(macOS 14.2, *) { AudioHardwareDestroyProcessTap(tapID) }
            tapID = AudioObjectID(kAudioObjectUnknown)
        }
        ioDeviceID = AudioObjectID(kAudioObjectUnknown)
        session = nil
    }

    // MARK: Core Audio object construction

    @available(macOS 14.2, *)
    private func createTap() throws -> String {
        // Exclude our own process so the processed output is never re-captured (no feedback loop).
        var excluded: [AudioObjectID] = []
        var pid = getpid()
        var own = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var a = CA.address(kAudioHardwarePropertyTranslatePIDToProcessObject)
        if AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, UInt32(MemoryLayout<pid_t>.size), &pid, &size, &own) == noErr,
           own != kAudioObjectUnknown {
            excluded.append(own)
        }

        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: excluded)
        description.name = "XM5 Studio System Tap"
        description.uuid = UUID()
        description.isPrivate = true
        // Apps are silenced only while we are reading the tap, so if XM5 Studio quits or crashes,
        // audio returns to its normal unprocessed path automatically.
        description.muteBehavior = .mutedWhenTapped

        var id = AudioObjectID(kAudioObjectUnknown)
        let status = AudioHardwareCreateProcessTap(description, &id)
        guard status == noErr, id != kAudioObjectUnknown else { throw RouterError.tapCreationFailed(status) }
        tapID = id
        return description.uuid.uuidString
    }

    private func describeTapFormat() -> String {
        let asbd: AudioStreamBasicDescription = CA.get(tapID, kAudioTapPropertyFormat, default: AudioStreamBasicDescription())
        guard asbd.mSampleRate > 0 else { return "unknown" }
        let isFloat = asbd.mFormatFlags & kAudioFormatFlagIsFloat != 0
        return "\(asbd.mChannelsPerFrame) ch · \(Int(asbd.mSampleRate)) Hz · \(asbd.mBitsPerChannel)-bit \(isFloat ? "float" : "int")"
    }

    private func createAggregate(outputUID: String, tapUID: String, autoStart: Bool) throws {
        let description: [String: Any] = [
            kAudioAggregateDeviceNameKey: "XM5 Studio Engine",
            kAudioAggregateDeviceUIDKey: "\(AudioDeviceManager.engineUIDPrefix).\(UUID().uuidString)",
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceClockDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: autoStart,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: tapUID, kAudioSubTapDriftCompensationKey: true]],
        ]
        var id = AudioObjectID(kAudioObjectUnknown)
        let status = AudioHardwareCreateAggregateDevice(description as CFDictionary, &id)
        guard status == noErr, id != kAudioObjectUnknown else { throw RouterError.aggregateCreationFailed(status) }
        aggregateID = id
    }

    private func createIOProc(mode: RouterMode) throws {
        let processor = self.processor
        let sL = scratchL, sR = scratchR
        let maxFrames = Self.scratchFrames
        let useInput = mode == .systemWide
        var ticksToNs = mach_timebase_info_data_t()
        mach_timebase_info(&ticksToNs)
        let numer = Double(ticksToNs.numer), denom = Double(ticksToNs.denom)
        let telemetry = processor.telemetry

        let block: AudioDeviceIOBlock = { _, inInputData, _, outOutputData, _ in
            let t0 = mach_absolute_time()
            let outList = UnsafeMutableAudioBufferListPointer(outOutputData)
            guard outList.count > 0, outList[0].mNumberChannels > 0 else { return }
            var frames = Int(outList[0].mDataByteSize) / (MemoryLayout<Float>.size * Int(outList[0].mNumberChannels))
            frames = min(frames, maxFrames)
            if frames == 0 { return }

            // 1. Gather the tap's stereo mix (the tap stream is the last input stream of the aggregate).
            if useInput {
                let inList = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inInputData))
                let n = inList.count
                if n > 0, let last = inList[n - 1].mData {
                    let ch = Int(inList[n - 1].mNumberChannels)
                    let p = last.assumingMemoryBound(to: Float.self)
                    let avail = Int(inList[n - 1].mDataByteSize) / (MemoryLayout<Float>.size * max(ch, 1))
                    let count = min(frames, avail)
                    if ch >= 2 {
                        for i in 0..<count { sL[i] = p[i * ch]; sR[i] = p[i * ch + 1] }
                    } else if ch == 1, n >= 2, let prev = inList[n - 2].mData, inList[n - 2].mNumberChannels == 1 {
                        let pl = prev.assumingMemoryBound(to: Float.self)
                        for i in 0..<count { sL[i] = pl[i]; sR[i] = p[i] }
                    } else {
                        for i in 0..<count { sL[i] = p[i]; sR[i] = p[i] }
                    }
                    if count < frames { for i in count..<frames { sL[i] = 0; sR[i] = 0 } }
                } else {
                    for i in 0..<frames { sL[i] = 0; sR[i] = 0 }
                }
            } else {
                for i in 0..<frames { sL[i] = 0; sR[i] = 0 }
            }

            // 2. DSP.
            processor.process(left: sL, right: sR, frames: frames)

            // 3. Write the first stereo pair of the physical output; silence any other channels.
            var channelBase = 0
            for b in 0..<outList.count {
                guard let data = outList[b].mData else { continue }
                let ch = Int(outList[b].mNumberChannels)
                let out = data.assumingMemoryBound(to: Float.self)
                let bufFrames = min(frames, Int(outList[b].mDataByteSize) / (MemoryLayout<Float>.size * max(ch, 1)))
                for c in 0..<ch {
                    let global = channelBase + c
                    if global == 0 { for i in 0..<bufFrames { out[i * ch + c] = sL[i] } }
                    else if global == 1 { for i in 0..<bufFrames { out[i * ch + c] = sR[i] } }
                    else { for i in 0..<bufFrames { out[i * ch + c] = 0 } }
                }
                channelBase += ch
            }

            // 4. Load accounting.
            let elapsedNs = Double(mach_absolute_time() - t0) * numer / denom
            let budgetNs = Double(frames) / processor.sampleRate * 1e9
            let load = elapsedNs / budgetNs
            telemetry.dspLoad = telemetry.dspLoad * 0.95 + load * 0.05
            if load > telemetry.dspLoadPeak { telemetry.dspLoadPeak = load }
        }

        var id: AudioDeviceIOProcID?
        let status = AudioDeviceCreateIOProcIDWithBlock(&id, ioDeviceID, nil, block)
        guard status == noErr, let id else { throw RouterError.ioProcCreationFailed(status) }
        procID = id
    }

    private func installListeners() {
        let telemetry = processor.telemetry
        let overload: AudioObjectPropertyListenerBlock = { _, _ in telemetry.overloads &+= 1 }
        var a = CA.address(kAudioDeviceProcessorOverload)
        if AudioObjectAddPropertyListenerBlock(ioDeviceID, &a, DispatchQueue.main, overload) == noErr { overloadListener = overload }

        let alive: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self else { return }
            let isAlive: UInt32 = CA.get(self.outputDeviceID, kAudioDevicePropertyDeviceIsAlive, default: 0)
            if isAlive == 0 { self.onDeviceLost?() }
        }
        var b = CA.address(kAudioDevicePropertyDeviceIsAlive)
        if AudioObjectAddPropertyListenerBlock(outputDeviceID, &b, DispatchQueue.main, alive) == noErr { aliveListener = alive }
    }

    private func removeListeners() {
        if let overloadListener, ioDeviceID != kAudioObjectUnknown {
            var a = CA.address(kAudioDeviceProcessorOverload)
            AudioObjectRemovePropertyListenerBlock(ioDeviceID, &a, DispatchQueue.main, overloadListener)
        }
        if let aliveListener, outputDeviceID != kAudioObjectUnknown {
            var b = CA.address(kAudioDevicePropertyDeviceIsAlive)
            AudioObjectRemovePropertyListenerBlock(outputDeviceID, &b, DispatchQueue.main, aliveListener)
        }
        overloadListener = nil
        aliveListener = nil
    }

    private func estimateLatency(bufferFrames: Int, mode: RouterMode) -> Int {
        let out = kAudioObjectPropertyScopeOutput
        let deviceLatency = Int(CA.get(outputDeviceID, kAudioDevicePropertyLatency, scope: out, default: UInt32(0)))
        let safety = Int(CA.get(outputDeviceID, kAudioDevicePropertySafetyOffset, scope: out, default: UInt32(0)))
        let streams = CA.array(outputDeviceID, kAudioDevicePropertyStreams, scope: out, of: AudioStreamID.self)
        let streamLatency = streams.first.map { Int(CA.get($0, kAudioStreamPropertyLatency, default: UInt32(0))) } ?? 0
        // Tap capture adds one buffer of input; output adds one buffer plus driver/safety latency.
        let capture = mode == .systemWide ? bufferFrames : 0
        return capture + bufferFrames + deviceLatency + safety + streamLatency
    }
}
