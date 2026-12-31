import Foundation

/// Headers of the RAR 5.0 container, after the description RARLAB publishes:
/// https://www.rarlab.com/technote.htm
///
/// Files are stored, not compressed. RAR's compression method is proprietary
/// and is deliberately not implemented here.
public enum RarFormat {
    public static let signature: [UInt8] = [0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0x01, 0x00]

    /// AES works in blocks of this size; encrypted data and headers are padded to it.
    public static let blockSize = 16

    /// How encrypted data was encrypted, as the reader needs to know it.
    public struct Encryption: Sendable, Equatable {
        /// PBKDF2 runs two to this power times. RAR itself uses 15.
        public static let iterationsLog2: UInt8 = 15

        public let salt: [UInt8]
        public let initializationVector: [UInt8]

        public init(salt: [UInt8], initializationVector: [UInt8]) {
            self.salt = salt
            self.initializationVector = initializationVector
        }
    }

    /// One file, folder or link, or one part of a file that spans several volumes.
    public struct Entry: Sendable, Equatable {
        public var name: String
        public var isDirectory = false
        /// Set for symbolic links.
        public var linkTarget: String?
        public var linkLeadsToDirectory = false
        public var unpackedSize: UInt64 = 0
        /// Size of the data that follows this header in this volume.
        public var packedSize: UInt64 = 0
        /// Unix file type and permissions.
        public var mode: UInt32
        public var modified: UInt32
        /// Of the original file or, while more parts follow, of the packed part.
        public var checksum: UInt32 = 0
        public var encryption: Encryption?
        public var continuesPrevious = false
        public var continuesInNext = false

        public init(name: String, mode: UInt32, modified: UInt32) {
            self.name = name
            self.mode = mode
            self.modified = modified
        }
    }

    // MARK: Headers

    /// Comes first when file names are hidden; every later header is encrypted.
    public static func encryptionHeader(salt: [UInt8]) -> [UInt8] {
        // Version 0 is AES-256. No password check data: a wrong password shows
        // as a checksum error in the first header.
        header(type: 4, fields: vint(0) + vint(0) + [Encryption.iterationsLog2] + salt)
    }

    /// - Parameter volume: zero-based number in a split archive, `nil` for a whole one.
    public static func mainHeader(volume: Int?) -> [UInt8] {
        switch volume {
        case nil: header(type: 1, fields: vint(0))
        case 0?: header(type: 1, fields: vint(0x1))
        case let number?: header(type: 1, fields: vint(0x1 | 0x2) + vint(UInt64(number)))
        }
    }

    public static func endHeader(moreVolumesFollow: Bool) -> [UInt8] {
        header(type: 5, fields: vint(moreVolumesFollow ? 1 : 0))
    }

    public static func fileHeader(_ entry: Entry) -> [UInt8] {
        // The data flag is set even for folders with no data: libarchive, which
        // Windows uses to open RAR files, refuses headers without it.
        var flags: UInt64 = 0x2
        if entry.continuesPrevious { flags |= 0x8 }
        if entry.continuesInNext { flags |= 0x10 }

        let hasChecksum = !entry.isDirectory && entry.linkTarget == nil
        var fields = vint((entry.isDirectory ? 0x1 : 0) | 0x2 | (hasChecksum ? 0x4 : 0))
        fields += vint(entry.unpackedSize)
        fields += vint(UInt64(entry.mode))
        fields += bytes(entry.modified)
        if hasChecksum { fields += bytes(entry.checksum) }
        fields += vint(0)  // method 0: stored
        fields += vint(1)  // made on Unix, so `mode` means what it says
        fields += vint(UInt64(entry.name.utf8.count)) + entry.name.utf8

        var extra: [UInt8] = []
        if let encryption = entry.encryption {
            extra += record(
                type: 1,
                vint(0) + vint(0) + [Encryption.iterationsLog2] + encryption.salt + encryption.initializationVector)
        }
        if let target = entry.linkTarget {
            extra += record(
                type: 5,
                vint(1) + vint(entry.linkLeadsToDirectory ? 1 : 0) + vint(UInt64(target.utf8.count)) + target.utf8)
        }
        return header(type: 2, flags: flags, extra: extra, dataSize: entry.packedSize, fields: fields)
    }

    // MARK: Encoding

    /// Variable-length integer: seven bits per byte, lowest first.
    public static func vint(_ value: UInt64) -> [UInt8] {
        var rest = value
        var result: [UInt8] = []
        repeat {
            let low = UInt8(rest & 0x7F)
            rest >>= 7
            result.append(rest == 0 ? low : low | 0x80)
        } while rest != 0
        return result
    }

    private static func header(
        type: UInt64, flags: UInt64 = 0, extra: [UInt8] = [], dataSize: UInt64? = nil, fields: [UInt8]
    ) -> [UInt8] {
        var body = vint(type) + vint(flags | (extra.isEmpty ? 0 : 0x1))
        if !extra.isEmpty { body += vint(UInt64(extra.count)) }
        if let dataSize { body += vint(dataSize) }
        body += fields + extra
        let sized = vint(UInt64(body.count)) + body
        return bytes(CRC32.of(sized)) + sized
    }

    private static func record(type: UInt64, _ data: [UInt8]) -> [UInt8] {
        let body = vint(type) + data
        return vint(UInt64(body.count)) + body
    }

    private static func bytes(_ value: UInt32) -> [UInt8] {
        withUnsafeBytes(of: value.littleEndian) { Array($0) }
    }
}

/// CRC-32 as in ZIP and RAR, eight bytes at a time.
public struct CRC32: Sendable {
    private var state: UInt32 = 0xFFFF_FFFF

    public init() {}

    public var value: UInt32 { ~state }

    public static func of(_ bytes: [UInt8]) -> UInt32 {
        var checksum = CRC32()
        bytes.withUnsafeBytes { checksum.update($0) }
        return checksum.value
    }

    public mutating func update(_ bytes: UnsafeRawBufferPointer) {
        Self.tables.withUnsafeBufferPointer { table in
            var crc = state
            var offset = 0
            while bytes.count - offset >= 8 {
                let low = UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: offset, as: UInt32.self)) ^ crc
                let high = UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: offset + 4, as: UInt32.self))
                crc =
                    table[1792 + Int(low & 0xFF)] ^ table[1536 + Int(low >> 8 & 0xFF)]
                    ^ table[1280 + Int(low >> 16 & 0xFF)] ^ table[1024 + Int(low >> 24)]
                crc ^=
                    table[768 + Int(high & 0xFF)] ^ table[512 + Int(high >> 8 & 0xFF)]
                    ^ table[256 + Int(high >> 16 & 0xFF)] ^ table[Int(high >> 24)]
                offset += 8
            }
            while offset < bytes.count {
                crc = crc >> 8 ^ table[Int((crc ^ UInt32(bytes[offset])) & 0xFF)]
                offset += 1
            }
            state = crc
        }
    }

    /// Eight tables of 256 entries, one after another.
    private static let tables: [UInt32] = {
        var tables = [UInt32](repeating: 0, count: 8 * 256)
        for index in 0..<256 {
            var value = UInt32(index)
            for _ in 0..<8 { value = value & 1 == 1 ? value >> 1 ^ 0xEDB8_8320 : value >> 1 }
            tables[index] = value
        }
        for index in 256..<tables.count {
            tables[index] = tables[index - 256] >> 8 ^ tables[Int(tables[index - 256] & 0xFF)]
        }
        return tables
    }()
}
