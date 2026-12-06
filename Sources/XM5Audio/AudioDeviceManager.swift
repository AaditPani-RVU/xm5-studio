import CoreAudio
import Foundation

public enum TransportType: String, Sendable, Hashable {
    case builtIn, bluetooth, bluetoothLE, usb, hdmi, displayPort, airPlay, virtual, aggregate, thunderbolt, pci, unknown

    init(code: UInt32) {
        switch code {
        case kAudioDeviceTransportTypeBuiltIn: self = .builtIn
        case kAudioDeviceTransportTypeBluetooth: self = .bluetooth
        case kAudioDeviceTransportTypeBluetoothLE: self = .bluetoothLE
        case kAudioDeviceTransportTypeUSB: self = .usb
        case kAudioDeviceTransportTypeHDMI: self = .hdmi
        case kAudioDeviceTransportTypeDisplayPort: self = .displayPort
        case kAudioDeviceTransportTypeAirPlay: self = .airPlay
        case kAudioDeviceTransportTypeVirtual: self = .virtual
        case kAudioDeviceTransportTypeAggregate, kAudioDeviceTransportTypeAutoAggregate: self = .aggregate
        case kAudioDeviceTransportTypeThunderbolt: self = .thunderbolt
        case kAudioDeviceTransportTypePCI: self = .pci
        default: self = .unknown
        }
    }

    public var displayName: String {
        switch self {
        case .builtIn: "Built-in"
        case .bluetooth: "Bluetooth"
        case .bluetoothLE: "Bluetooth LE"
        case .usb: "USB"
        case .hdmi: "HDMI"
        case .displayPort: "DisplayPort"
        case .airPlay: "AirPlay"
        case .virtual: "Virtual"
        case .aggregate: "Aggregate"
        case .thunderbolt: "Thunderbolt"
        case .pci: "PCI"
        case .unknown: "Unknown"
        }
    }

    public var isBluetooth: Bool { self == .bluetooth || self == .bluetoothLE }
}

public struct AudioOutputDevice: Identifiable, Hashable, Sendable {
    public let id: AudioObjectID
    public let uid: String
    public let name: String
    public let manufacturer: String
    public let transport: TransportType
    public let sampleRate: Double
    public let outputChannels: Int
    public let isDefaultOutput: Bool
    public let isAlive: Bool
    public let dataSourceName: String?

    /// The Mac's 3.5 mm jack. A wired WH-1000XM5 appears here as a generic device — macOS
    /// cannot know which headphones are plugged in.
    public var isHeadphoneJack: Bool {
        transport == .builtIn && (name.localizedCaseInsensitiveContains("headphone") ||
                                  (dataSourceName?.localizedCaseInsensitiveContains("headphone") ?? false))
    }

    /// Bluetooth device whose reported name contains "WH-1000XM5". This is only a hint —
    /// devices can be renamed — so the UI asks the user to confirm before applying XM5 profiles.
    public var nameSuggestsXM5: Bool {
        transport.isBluetooth && name.range(of: "WH-1000XM5", options: [.caseInsensitive]) != nil
    }

    public var displayName: String {
        if let ds = dataSourceName, !ds.isEmpty, ds != name, transport == .builtIn { return "\(name) (\(ds))" }
        return name
    }
}

/// Enumerates output devices and notifies on hot-plug / default-device changes.
/// Listener callbacks are delivered on the main queue.
public final class AudioDeviceManager: @unchecked Sendable {
    public static let engineUIDPrefix = "com.xm5studio.engine"

    public var onChange: (() -> Void)?
    private var listeners: [(AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []

    public init() {
        let system = AudioObjectID(kAudioObjectSystemObject)
        for selector in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultOutputDevice] {
            var a = CA.address(selector)
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.onChange?() }
            if AudioObjectAddPropertyListenerBlock(system, &a, DispatchQueue.main, block) == noErr {
                listeners.append((a, block))
            }
        }
    }

    deinit {
        let system = AudioObjectID(kAudioObjectSystemObject)
        for (addr, block) in listeners {
            var a = addr
            AudioObjectRemovePropertyListenerBlock(system, &a, DispatchQueue.main, block)
        }
    }

    public func outputDevices() -> [AudioOutputDevice] {
        let defaultID = CA.defaultOutputDevice()
        return CA.devices().compactMap { id -> AudioOutputDevice? in
            let channels = CA.channelCount(id, scope: kAudioObjectPropertyScopeOutput)
            guard channels > 0, let uid = CA.string(id, kAudioDevicePropertyDeviceUID) else { return nil }
            if uid.hasPrefix(Self.engineUIDPrefix) { return nil }
            var dataSource: String?
            if CA.has(id, kAudioDevicePropertyDataSource, scope: kAudioObjectPropertyScopeOutput) {
                var source: UInt32 = CA.get(id, kAudioDevicePropertyDataSource, scope: kAudioObjectPropertyScopeOutput, default: 0)
                var name: Unmanaged<CFString>?
                var translation = AudioValueTranslation(
                    mInputData: withUnsafeMutablePointer(to: &source) { UnsafeMutableRawPointer($0) },
                    mInputDataSize: UInt32(MemoryLayout<UInt32>.size),
                    mOutputData: withUnsafeMutablePointer(to: &name) { UnsafeMutableRawPointer($0) },
                    mOutputDataSize: UInt32(MemoryLayout<Unmanaged<CFString>?>.size))
                var a = CA.address(kAudioDevicePropertyDataSourceNameForIDCFString, kAudioObjectPropertyScopeOutput)
                var size = UInt32(MemoryLayout<AudioValueTranslation>.size)
                if AudioObjectGetPropertyData(id, &a, 0, nil, &size, &translation) == noErr, let n = name {
                    dataSource = n.takeRetainedValue() as String
                }
            }
            return AudioOutputDevice(
                id: id, uid: uid,
                name: CA.string(id, kAudioObjectPropertyName) ?? "Unknown device",
                manufacturer: CA.string(id, kAudioObjectPropertyManufacturer) ?? "",
                transport: TransportType(code: CA.get(id, kAudioDevicePropertyTransportType, default: UInt32(0))),
                sampleRate: CA.get(id, kAudioDevicePropertyNominalSampleRate, default: Float64(0)),
                outputChannels: channels,
                isDefaultOutput: id == defaultID,
                isAlive: CA.get(id, kAudioDevicePropertyDeviceIsAlive, default: UInt32(1)) != 0,
                dataSourceName: dataSource)
        }
    }

    /// Changes the macOS default output device (what other apps play to).
    @discardableResult
    public func setDefaultOutput(_ id: AudioObjectID) -> Bool {
        CA.set(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, id) == noErr
    }
}
