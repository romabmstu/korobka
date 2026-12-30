import Foundation

/// What the table of contents of a ZIP file says about names and encryption.
///
/// The engine lists files well but hides the details that decide whether an
/// archive survives the trip to Windows, so the table is read here directly.
/// Input is untrusted: every offset is checked before use.
public struct ZipReport: Sendable, Equatable {
    public enum Encryption: Sendable, Equatable {
        case none, zipCrypto, aes
    }

    public enum Problem: Sendable, Hashable, CaseIterable {
        /// UTF-8 names without the UTF-8 mark: Explorer shows garbage. This is
        /// what "Compress" in Finder produces.
        case unmarkedNames
        case decomposedNames
        case macJunk
        case forbiddenNames
    }

    public private(set) var entryCount = 0
    public private(set) var encryption = Encryption.none
    /// Raw names that are not ASCII and carry no encoding mark.
    public private(set) var unmarkedNames: [Data] = []
    public private(set) var decomposedCount = 0
    public private(set) var junkCount = 0
    public private(set) var forbiddenCount = 0

    /// `true` when unmarked names are valid UTF-8, as macOS and Linux write them.
    public private(set) var unmarkedNamesAreUTF8 = false

    public var problems: Set<Problem> {
        var problems: Set<Problem> = []
        if !unmarkedNames.isEmpty, unmarkedNamesAreUTF8 { problems.insert(.unmarkedNames) }
        if decomposedCount > 0 { problems.insert(.decomposedNames) }
        if junkCount > 0 { problems.insert(.macJunk) }
        if forbiddenCount > 0 { problems.insert(.forbiddenNames) }
        return problems
    }

    /// `nil` when the file is not a readable ZIP archive.
    public static func read(_ url: URL) -> ZipReport? {
        guard let data = try? Data(contentsOf: url, options: .alwaysMapped) else { return nil }
        return ZipReport(data)
    }

    public init?(_ data: Data) {
        let bytes = LittleEndianReader(data)
        guard let directory = Self.locateDirectory(in: bytes) else { return nil }

        var offset = directory.offset
        var remaining = directory.count
        while remaining > 0, bytes.uint32(at: offset) == 0x0201_4B50 {
            guard
                let flags = bytes.uint16(at: offset + 8),
                let method = bytes.uint16(at: offset + 10),
                let nameLength = bytes.uint16(at: offset + 28).map(Int.init),
                let extraLength = bytes.uint16(at: offset + 30).map(Int.init),
                let commentLength = bytes.uint16(at: offset + 32).map(Int.init),
                let name = bytes.bytes(at: offset + 46, count: nameLength),
                let extra = bytes.bytes(at: offset + 46 + nameLength, count: extraLength)
            else { break }

            entryCount += 1
            if flags & 0x1 != 0 {
                if method == 99 { encryption = .aes } else if encryption == .none { encryption = .zipCrypto }
            }
            inspect(name, isMarked: flags & 0x800 != 0 || Self.hasUnicodeName(extra))
            offset += 46 + nameLength + extraLength + commentLength
            remaining -= 1
        }
        guard entryCount > 0 || directory.count == 0 else { return nil }
        unmarkedNamesAreUTF8 = unmarkedNames.allSatisfy { String(validating: $0) != nil }
    }

    private mutating func inspect(_ raw: Data, isMarked: Bool) {
        if raw.contains(where: { $0 >= 0x80 }), !isMarked { unmarkedNames.append(raw) }
        guard let path = String(validating: raw) else { return }
        if MacJunk.isJunk(archivePath: path) {
            junkCount += 1
            return
        }
        var issues: Set<NameIssue> = []
        for part in path.split(separator: "/") { issues.formUnion(WindowsNames.issues(in: String(part))) }
        if issues.contains(.decomposed) { decomposedCount += 1 }
        // Old Windows tools write backslashes as separators; that is not a Mac problem.
        if !issues.isDisjoint(with: [.forbiddenCharacter, .reservedName, .trailingDotOrSpace]), !path.contains("\\") {
            forbiddenCount += 1
        }
    }

    /// Info-ZIP "Unicode Path" extra field.
    private static func hasUnicodeName(_ extra: Data) -> Bool {
        let bytes = LittleEndianReader(extra)
        var offset = 0
        while let id = bytes.uint16(at: offset), let size = bytes.uint16(at: offset + 2) {
            if id == 0x7075 { return true }
            offset += 4 + Int(size)
        }
        return false
    }

    private static func locateDirectory(in bytes: LittleEndianReader) -> (offset: Int, count: Int)? {
        // The end record is 22 bytes plus a comment of up to 65535 bytes.
        var end = bytes.count - 22
        let lowest = max(0, bytes.count - 22 - 65_535)
        while end >= lowest {
            if bytes.uint32(at: end) == 0x0605_4B50 { break }
            end -= 1
        }
        guard end >= lowest, end >= 0,
            let count = bytes.uint16(at: end + 10),
            let offset = bytes.uint32(at: end + 16)
        else { return nil }

        if count == 0xFFFF || offset == 0xFFFF_FFFF, let large = locateZip64Directory(in: bytes, end: end) {
            return large
        }
        return (Int(offset), Int(count))
    }

    private static func locateZip64Directory(in bytes: LittleEndianReader, end: Int) -> (offset: Int, count: Int)? {
        let locator = end - 20
        guard locator >= 0, bytes.uint32(at: locator) == 0x0706_4B50,
            let recordOffset = bytes.uint64(at: locator + 8).flatMap(Int.init(exactly:)),
            bytes.uint32(at: recordOffset) == 0x0606_4B50,
            let count = bytes.uint64(at: recordOffset + 32).flatMap(Int.init(exactly:)),
            let offset = bytes.uint64(at: recordOffset + 48).flatMap(Int.init(exactly:))
        else { return nil }
        return (offset, count)
    }
}

/// Bounds-checked little-endian access; every read past the end is `nil`.
struct LittleEndianReader {
    private let data: Data
    var count: Int { data.count }

    init(_ data: Data) { self.data = data }

    func bytes(at offset: Int, count: Int) -> Data? {
        guard offset >= 0, count >= 0, offset <= data.count, count <= data.count - offset else { return nil }
        let start = data.startIndex + offset
        return Data(data[start..<start + count])
    }

    func uint16(at offset: Int) -> UInt16? { integer(at: offset) }
    func uint32(at offset: Int) -> UInt32? { integer(at: offset) }
    func uint64(at offset: Int) -> UInt64? { integer(at: offset) }

    private func integer<T: FixedWidthInteger>(at offset: Int) -> T? {
        let size = MemoryLayout<T>.size
        guard offset >= 0, offset <= data.count - size else { return nil }
        let start = data.startIndex + offset
        var value: T = 0
        for index in 0..<size { value |= T(data[start + index]) << (8 * index) }
        return value
    }
}
