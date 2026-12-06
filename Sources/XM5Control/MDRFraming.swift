import Foundation

// Sony "MDR" framing, as spoken by Sony headphones over a Bluetooth RFCOMM serial channel.
//
//   0x3E | escape( type, seq, size[4, big-endian], payload…, checksum ) | 0x3C
//
// `checksum` is the 8-bit sum of everything between the markers before escaping. The bytes
// 0x3C, 0x3D and 0x3E inside the body are escaped as 0x3D followed by 0x2C, 0x2D, 0x2E.
//
// The protocol was reverse-engineered by the open-source SonyHeadphonesClient projects; the
// unit tests replay packets captured from a real V2-protocol Sony device.

public struct MDRPacket: Equatable, Sendable {
    public var type: UInt8
    public var seq: UInt8
    public var payload: [UInt8]

    public init(type: UInt8, seq: UInt8, payload: [UInt8] = []) {
        self.type = type
        self.seq = seq
        self.payload = payload
    }

    /// Data-type bytes seen on the wire.
    public enum DataType {
        public static let ack: UInt8 = 0x01
        public static let dataMDR: UInt8 = 0x0C
        public static let dataMDRNo2: UInt8 = 0x0E
    }

    public var isAck: Bool { type == DataType.ack }
}

public enum MDRFraming {
    public static let startMarker: UInt8 = 0x3E
    public static let endMarker: UInt8 = 0x3C
    static let escapeMarker: UInt8 = 0x3D

    public static func checksum(_ bytes: some Sequence<UInt8>) -> UInt8 {
        bytes.reduce(0) { $0 &+ $1 }
    }

    public static func encode(_ packet: MDRPacket) -> [UInt8] {
        var body: [UInt8] = [packet.type, packet.seq]
        let n = UInt32(packet.payload.count)
        body += [UInt8(n >> 24 & 0xFF), UInt8(n >> 16 & 0xFF), UInt8(n >> 8 & 0xFF), UInt8(n & 0xFF)]
        body += packet.payload
        body.append(checksum(body))

        var out: [UInt8] = [startMarker]
        out.reserveCapacity(body.count + 8)
        for b in body {
            switch b {
            case 0x3C: out += [escapeMarker, 0x2C]
            case 0x3D: out += [escapeMarker, 0x2D]
            case 0x3E: out += [escapeMarker, 0x2E]
            default: out.append(b)
            }
        }
        out.append(endMarker)
        return out
    }

    /// Decodes the bytes *between* the markers. Returns nil for malformed frames.
    static func decodeBody(_ escaped: ArraySlice<UInt8>) -> MDRPacket? {
        var body: [UInt8] = []
        body.reserveCapacity(escaped.count)
        var it = escaped.makeIterator()
        while let b = it.next() {
            if b == escapeMarker {
                guard let e = it.next() else { return nil }
                switch e {
                case 0x2C: body.append(0x3C)
                case 0x2D: body.append(0x3D)
                case 0x2E: body.append(0x3E)
                default: return nil
                }
            } else {
                body.append(b)
            }
        }
        // type, seq, size[4], checksum
        guard body.count >= 7 else { return nil }
        let sum = body.last!
        guard checksum(body.dropLast()) == sum else { return nil }
        let size = Int(body[2]) << 24 | Int(body[3]) << 16 | Int(body[4]) << 8 | Int(body[5])
        let payload = Array(body[6..<(body.count - 1)])
        guard payload.count == size else { return nil }
        return MDRPacket(type: body[0], seq: body[1], payload: payload)
    }
}

/// Reassembles packets from an arbitrarily chunked byte stream. RFCOMM may split or coalesce frames.
public struct MDRDeframer {
    private var buffer: [UInt8] = []
    /// Frames discarded for bad escaping, checksum or length. Useful for diagnostics.
    public private(set) var droppedFrames = 0
    private let maxBuffer = 1 << 16

    public init() {}

    public mutating func reset() { buffer.removeAll(keepingCapacity: true) }

    public mutating func feed(_ bytes: [UInt8]) -> [MDRPacket] {
        buffer += bytes
        var packets: [MDRPacket] = []
        while true {
            // Resynchronise on the start marker.
            guard let start = buffer.firstIndex(of: MDRFraming.startMarker) else {
                buffer.removeAll(keepingCapacity: true)
                break
            }
            if start > 0 { buffer.removeFirst(start) }
            // A second start marker before an end marker means the first frame was truncated.
            guard let stop = buffer.dropFirst().firstIndex(where: { $0 == MDRFraming.endMarker || $0 == MDRFraming.startMarker }) else {
                break   // incomplete: wait for more bytes
            }
            if buffer[stop] == MDRFraming.startMarker {
                droppedFrames += 1
                buffer.removeFirst(stop)
                continue
            }
            let body = buffer[1..<stop]
            if let p = MDRFraming.decodeBody(body) { packets.append(p) } else { droppedFrames += 1 }
            buffer.removeFirst(stop + 1)
        }
        if buffer.count > maxBuffer { buffer.removeAll(keepingCapacity: true) }
        return packets
    }
}
