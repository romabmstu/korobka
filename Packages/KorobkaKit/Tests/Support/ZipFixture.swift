import Foundation

/// Writes minimal ZIP archives with full control over raw names and flags,
/// to reproduce what other archivers get wrong.
public struct ZipFixture {
    private var body = Data()
    private var directory = Data()
    private var count: UInt16 = 0

    public init() {}

    public mutating func add(_ name: [UInt8], content: String = "data", utf8Flag: Bool = false) {
        let bytes = Array(content.utf8)
        let offset = UInt32(body.count)
        var common = Data()
        common.append(UInt16(20))  // version needed
        common.append(UInt16(utf8Flag ? 0x800 : 0))
        common.append(UInt16(0))  // stored
        common.append(UInt16(0))  // time
        common.append(UInt16(0x5A21))  // date
        common.append(Self.crc32(bytes))
        common.append(UInt32(bytes.count))
        common.append(UInt32(bytes.count))
        common.append(UInt16(name.count))
        common.append(UInt16(0))  // extra field

        body.append(UInt32(0x0403_4B50))
        body.append(common)
        body.append(contentsOf: name)
        body.append(contentsOf: bytes)

        directory.append(UInt32(0x0201_4B50))
        directory.append(UInt16(20))  // made by
        directory.append(common)
        directory.append(UInt16(0))  // comment
        directory.append(UInt16(0))  // disk
        directory.append(UInt16(0))  // internal attributes
        directory.append(UInt32(0))  // external attributes
        directory.append(offset)
        directory.append(contentsOf: name)
        count += 1
    }

    public mutating func add(_ name: String, content: String = "data", utf8Flag: Bool = false) {
        add(Array(name.utf8), content: content, utf8Flag: utf8Flag)
    }

    public var data: Data {
        var result = body
        result.append(directory)
        result.append(UInt32(0x0605_4B50))
        result.append(UInt16(0))
        result.append(UInt16(0))
        result.append(count)
        result.append(count)
        result.append(UInt32(directory.count))
        result.append(UInt32(body.count))
        result.append(UInt16(0))
        return result
    }

    private static func crc32(_ bytes: [UInt8]) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in bytes {
            crc ^= UInt32(byte)
            for _ in 0..<8 { crc = crc & 1 == 1 ? (crc >> 1) ^ 0xEDB8_8320 : crc >> 1 }
        }
        return ~crc
    }
}

extension Data {
    fileprivate mutating func append<T: FixedWidthInteger>(_ value: T) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }
}

/// One Russian path the way Windows archivers store it.
public enum LegacyName {
    public static let text = "Документы/Отчёт за июль.txt"

    public static let cp866: [UInt8] = [
        0x84, 0xAE, 0xAA, 0xE3, 0xAC, 0xA5, 0xAD, 0xE2, 0xEB, 0x2F, 0x8E, 0xE2, 0xE7, 0xF1, 0xE2, 0x20, 0xA7, 0xA0,
        0x20, 0xA8, 0xEE, 0xAB, 0xEC, 0x2E, 0x74, 0x78, 0x74,
    ]

    public static let cp1251: [UInt8] = [
        0xC4, 0xEE, 0xEA, 0xF3, 0xEC, 0xE5, 0xED, 0xF2, 0xFB, 0x2F, 0xCE, 0xF2, 0xF7, 0xB8, 0xF2, 0x20, 0xE7, 0xE0,
        0x20, 0xE8, 0xFE, 0xEB, 0xFC, 0x2E, 0x74, 0x78, 0x74,
    ]
}
