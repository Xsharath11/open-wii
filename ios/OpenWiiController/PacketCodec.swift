import Foundation

// Byte layout matches protocol/gen_vectors.py. Multi-byte integers are big-endian.
enum PacketCodec {
    static let packetTypeJoin: UInt8 = 0x00
    static let packetTypeMotion: UInt8 = 0x01
    static let packetTypeEvent: UInt8 = 0x02

    static let eventRecenter: UInt8 = 0
    static let eventPause: UInt8 = 1
    static let eventResume: UInt8 = 2
    static let eventHit: UInt8 = 3
    static let eventBomb: UInt8 = 4

    static let triggerBit: UInt8 = 0x01
    static let motionPacketSize = 20
    static let eventPacketSize = 3
    static let fixedPointScale: Double = 1000
    static let protocolVersion = 1
    static let defaultTickHz = 60

    static func encodeJoin(deviceName: String, pin: String, protocolVersion: Int = PacketCodec.protocolVersion) -> Data {
        let json = "{\"type\":\"JOIN\",\"deviceName\":\(jsonString(deviceName)),\"pin\":\(jsonString(pin)),\"protocolVersion\":\(protocolVersion)}"
        var data = Data([packetTypeJoin])
        data.append(Data(json.utf8))
        return data
    }

    static func encodeMotion(
        playerSlot: UInt8,
        sequence: UInt32,
        dx: Double,
        dy: Double,
        buttons: UInt8,
        bladeAngle: Double = 0
    ) -> Data {
        var data = Data()
        data.reserveCapacity(motionPacketSize)
        data.append(packetTypeMotion)
        data.append(playerSlot)
        appendUInt32(sequence, to: &data)
        appendInt32(fixedPoint(dx), to: &data)
        appendInt32(fixedPoint(dy), to: &data)
        data.append(buttons)
        appendInt16(angleMillis(bladeAngle), to: &data)
        data.append(contentsOf: [UInt8](repeating: 0, count: 3))
        return data
    }

    static func encodeEvent(playerSlot: UInt8, eventCode: UInt8) -> Data {
        Data([packetTypeEvent, playerSlot, eventCode])
    }

    static func decodeEvent(_ packet: Data) -> UInt8? {
        guard packet.count == eventPacketSize, packet[0] == packetTypeEvent else { return nil }
        return packet[2]
    }

    static func decodeJoinAck(_ packet: Data) -> JoinAck? {
        guard let first = packet.first, first == packetTypeJoin, packet.count > 1 else { return nil }
        let body = packet.dropFirst()
        guard
            let object = try? JSONSerialization.jsonObject(with: Data(body)) as? [String: Any],
            (object["type"] as? String) == "JOIN_ACK",
            let slot = intValue(object["playerSlot"]),
            slot >= 1
        else { return nil }
        let sessionId = object["sessionId"] as? String ?? ""
        let parsedHz = intValue(object["tickHz"]) ?? defaultTickHz
        let tickHz = parsedHz > 0 ? parsedHz : defaultTickHz
        return JoinAck(playerSlot: slot, sessionId: sessionId, tickHz: tickHz)
    }

    static func fixedPoint(_ value: Double) -> Int32 {
        guard value.isFinite else { return 0 }
        let scaled = value * fixedPointScale
        if scaled >= Double(Int32.max) { return Int32.max }
        if scaled <= Double(Int32.min) { return Int32.min }
        return Int32(scaled.rounded())
    }

    private static func jsonString(_ value: String) -> String {
        guard let data = try? JSONEncoder().encode(value) else { return "\"\"" }
        return String(decoding: data, as: UTF8.self)
    }

    private static func appendUInt32(_ value: UInt32, to data: inout Data) {
        var big = value.bigEndian
        withUnsafeBytes(of: &big) { data.append(contentsOf: $0) }
    }

    private static func appendInt32(_ value: Int32, to data: inout Data) {
        var big = value.bigEndian
        withUnsafeBytes(of: &big) { data.append(contentsOf: $0) }
    }

    private static func appendInt16(_ value: Int16, to data: inout Data) {
        var big = value.bigEndian
        withUnsafeBytes(of: &big) { data.append(contentsOf: $0) }
    }

    static func angleMillis(_ radians: Double) -> Int16 {
        guard radians.isFinite else { return 0 }
        let scaled = (radians * fixedPointScale).rounded()
        if scaled > Double(Int16.max) { return Int16.max }
        if scaled < Double(Int16.min) { return Int16.min }
        return Int16(scaled)
    }

    private static func intValue(_ value: Any?) -> Int? {
        switch value {
        case let number as Int:
            return number
        case let number as NSNumber:
            return number.intValue
        default:
            return nil
        }
    }
}

struct JoinAck: Equatable {
    let playerSlot: Int
    let sessionId: String
    let tickHz: Int
}
