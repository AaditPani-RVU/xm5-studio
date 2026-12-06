import Foundation
import IOBluetooth

/// A Bluetooth device the Mac is paired with.
public struct PairedHeadphone: Identifiable, Hashable, Sendable {
    public var address: String
    public var name: String
    public var isConnected: Bool
    /// Looks like a Sony headphone/earbud by name (the V2 control service is Sony-specific).
    public var looksLikeSony: Bool
    public var id: String { address }

    public init(address: String, name: String, isConnected: Bool, looksLikeSony: Bool) {
        self.address = address
        self.name = name
        self.isConnected = isConnected
        self.looksLikeSony = looksLikeSony
    }
}

public enum PairedHeadphones {
    /// Sony "MDR" V2 control service (WH-1000XM5 and other recent models).
    public static let serviceUUID = "956C7B26-D49A-4BA8-B03F-B17D393CB6E2"

    @MainActor
    public static func list() -> [PairedHeadphone] {
        let devices = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        return devices.compactMap { d -> PairedHeadphone? in
            guard let address = d.addressString, let name = d.name else { return nil }
            let n = name.lowercased()
            let sony = ["wh-1000", "wf-1000", "wh-ch", "wh-h", "wf-c", "linkbuds", "sony", "wh-xb", "wf-xb"].contains { n.contains($0) }
            return PairedHeadphone(address: address, name: name, isConnected: d.isConnected(), looksLikeSony: sony)
        }
        .sorted { ($0.looksLikeSony ? 0 : 1, $0.name) < ($1.looksLikeSony ? 0 : 1, $1.name) }
    }
}

/// RFCOMM serial channel to a Sony headphone's control service via IOBluetooth.
/// IOBluetooth delivers delegate callbacks on the main run loop, which is where this class lives.
@MainActor
public final class BluetoothRFCOMMTransport: NSObject, MDRTransport, IOBluetoothRFCOMMChannelDelegate {
    public var onOpen: (() -> Void)?
    public var onData: (([UInt8]) -> Void)?
    public var onClose: ((String) -> Void)?

    private let address: String
    private var device: IOBluetoothDevice?
    private var channel: IOBluetoothRFCOMMChannel?
    private var opening = false
    private var pendingWrites: [NSData] = []   // keep buffers alive until writeAsync completes

    public init(address: String) {
        self.address = address
        super.init()
    }

    public func open() {
        guard !opening, channel == nil else { return }
        opening = true
        guard let device = IOBluetoothDevice(addressString: address) else {
            fail("That Bluetooth device isn't paired with this Mac.")
            return
        }
        self.device = device
        guard let uuid = Self.sdpUUID() else { fail("Internal error: invalid service UUID."); return }
        if let record = device.getServiceRecord(for: uuid) {
            openChannel(from: record)
        } else {
            // Not cached yet (or stale): ask the headphones. Completes in sdpQueryComplete.
            let status = device.performSDPQuery(self, uuids: [uuid])
            if status != kIOReturnSuccess { fail("Couldn't query the headphones (error \(String(format: "0x%x", status))). Are they switched on and in range?") }
        }
    }

    public func close() {
        opening = false
        let ch = channel
        channel = nil
        ch?.setDelegate(nil)
        _ = ch?.close()
        pendingWrites.removeAll()
    }

    public func send(_ bytes: [UInt8]) {
        guard let channel else { return }
        let data = NSData(bytes: bytes, length: bytes.count)
        pendingWrites.append(data)
        let status = channel.writeAsync(UnsafeMutableRawPointer(mutating: data.bytes), length: UInt16(bytes.count), refcon: nil)
        if status != kIOReturnSuccess {
            pendingWrites.removeAll { $0 === data }
            fail("Bluetooth write failed (\(String(format: "0x%x", status))).")
        }
    }

    // MARK: Opening

    private static func sdpUUID() -> IOBluetoothSDPUUID? {
        guard let u = UUID(uuidString: PairedHeadphones.serviceUUID) else { return nil }
        var bytes = withUnsafeBytes(of: u.uuid) { Array($0) }
        return IOBluetoothSDPUUID(bytes: &bytes, length: bytes.count)
    }

    private func openChannel(from record: IOBluetoothSDPServiceRecord) {
        var channelID: BluetoothRFCOMMChannelID = 0
        guard record.getRFCOMMChannelID(&channelID) == kIOReturnSuccess, let device else {
            fail("The headphones didn't offer a control channel. Is this a Sony model that supports the Headphones Connect app?")
            return
        }
        var ch: IOBluetoothRFCOMMChannel?
        let status = device.openRFCOMMChannelAsync(&ch, withChannelID: channelID, delegate: self)
        if status != kIOReturnSuccess {
            fail("Couldn't open the control channel (error \(String(format: "0x%x", status))). Make sure the headphones are on and not connected to another app.")
            return
        }
        channel = ch
    }

    private func fail(_ message: String) {
        opening = false
        close()
        onClose?(message)
    }

    // MARK: SDP callback (Objective-C informal protocol; selector must match exactly)

    @objc nonisolated public func sdpQueryComplete(_ device: IOBluetoothDevice!, status: IOReturn) {
        MainActor.assumeIsolated {
            guard opening, channel == nil else { return }
            if status == kIOReturnSuccess, let uuid = Self.sdpUUID(), let record = device.getServiceRecord(for: uuid) {
                openChannel(from: record)
            } else {
                fail("The headphones don't expose Sony's control service. Make sure they're powered on, in range, and paired.")
            }
        }
    }

    // MARK: IOBluetoothRFCOMMChannelDelegate

    nonisolated public func rfcommChannelOpenComplete(_ rfcommChannel: IOBluetoothRFCOMMChannel!, status error: IOReturn) {
        MainActor.assumeIsolated {
            opening = false
            if error == kIOReturnSuccess {
                channel = rfcommChannel
                onOpen?()
            } else {
                fail("Couldn't open the control channel (error \(String(format: "0x%x", error))). Make sure the headphones are on and not connected to another app.")
            }
        }
    }

    nonisolated public func rfcommChannelData(_ rfcommChannel: IOBluetoothRFCOMMChannel!, data dataPointer: UnsafeMutableRawPointer!, length dataLength: Int) {
        let bytes = Array(UnsafeBufferPointer(start: dataPointer.assumingMemoryBound(to: UInt8.self), count: dataLength))
        MainActor.assumeIsolated { onData?(bytes) }
    }

    nonisolated public func rfcommChannelWriteComplete(_ rfcommChannel: IOBluetoothRFCOMMChannel!, refcon: UnsafeMutableRawPointer!, status error: IOReturn) {
        MainActor.assumeIsolated {
            if !pendingWrites.isEmpty { pendingWrites.removeFirst() }
            if error != kIOReturnSuccess { fail("Bluetooth write failed (\(String(format: "0x%x", error))).") }
        }
    }

    nonisolated public func rfcommChannelClosed(_ rfcommChannel: IOBluetoothRFCOMMChannel!) {
        MainActor.assumeIsolated {
            guard channel != nil else { return }
            channel = nil
            opening = false
            onClose?("The headphones disconnected.")
        }
    }
}
