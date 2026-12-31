import Foundation
import KorobkaCore

/// Creates RAR archives without outside help: stored files, optional AES-256
/// with hidden names, optional volumes.
struct RarWriter {
    private let folder: String
    private let cipher: RarCipher?
    private let limit: Int64?
    private let total: Int64
    private let work: BlockingWork
    private let onProgress: ToolRunner.ProgressHandler

    private var volume: Volume
    private var volumeIndex = 0
    private let digits: Int
    private var written: Int64 = 0

    private static let chunk = 1 << 20

    /// Writes `archive.rar`, or `archive.part1.rar` and so on, into the folder.
    static func write(
        _ items: [PackingPlan.Item], into folder: String, options: PackingOptions, work: BlockingWork,
        onProgress: @escaping ToolRunner.ProgressHandler
    ) throws {
        var writer = try RarWriter(items, into: folder, options: options, work: work, onProgress: onProgress)
        for item in items {
            try work.checkpoint()
            try writer.add(item, keepingLinks: options.audience == .macOnly)
        }
        try writer.finishVolume(isLast: true)
    }

    private init(
        _ items: [PackingPlan.Item], into folder: String, options: PackingOptions, work: BlockingWork,
        onProgress: @escaping ToolRunner.ProgressHandler
    ) throws {
        self.folder = folder
        self.work = work
        self.onProgress = onProgress
        cipher = try options.effectivePassword.map { password throws(ArchiveError) in try RarCipher(password: password)
        }
        total = max(1, items.reduce(0) { $0 + $1.size })

        // Split only when one file cannot hold everything, headers included.
        let expected = items.reduce(total + 256) { $0 + 160 + Int64($1.path.utf8.count) }
        var limit = options.effectiveVolumeSize?.rawValue
        if let size = limit, expected <= size { limit = nil }
        let digits = limit.map { String(expected / $0 + 1).count } ?? 0
        self.limit = limit
        self.digits = digits

        let name = limit == nil ? "archive.rar" : Self.partName(0, digits: digits)
        volume = try Volume(folder + "/" + name)
        try startVolume()
    }

    // MARK: Entries

    private mutating func add(_ item: PackingPlan.Item, keepingLinks: Bool) throws {
        guard let info = PosixFile.info(item.source, followingLinks: !keepingLinks) else {
            throw ArchiveError.fileChanged(item.source)
        }
        let modified = UInt32(clamping: Int64(info.modified.timeIntervalSince1970))
        var entry = RarFormat.Entry(name: item.path, mode: info.mode, modified: modified)

        switch info.kind {
        case .directory:
            entry.isDirectory = true
            try writeWhole(entry)
        case .link:
            entry.linkTarget = PosixFile.linkTarget(item.source)
            entry.linkLeadsToDirectory = PosixFile.info(item.source, followingLinks: true)?.kind == .directory
            try writeWhole(entry)
        case .file:
            onProgress(EngineProgress(fraction: Double(written) / Double(total), currentFile: item.path))
            try writeFile(item.source, entry, size: info.size)
        case .other:
            throw ArchiveError.fileChanged(item.source)
        }
    }

    /// Folders, links and empty files: a header and nothing else.
    private mutating func writeWhole(_ entry: RarFormat.Entry) throws {
        let header = try encoded(RarFormat.fileHeader(entry))
        if !fits(header.count) { try nextVolume() }
        try volume.append(header)
    }

    private mutating func writeFile(_ path: String, _ template: RarFormat.Entry, size: Int64) throws {
        var entry = template
        entry.unpackedSize = UInt64(size)
        guard size > 0 else { return try writeWhole(entry) }

        let source = try SourceFile(path)
        var stream: RarCipher.Stream?
        if let cipher {
            let vector = RarCipher.random(RarFormat.blockSize)
            entry.encryption = .init(salt: cipher.salt, initializationVector: vector)
            stream = try cipher.stream(vector: vector)
        }
        let padding = cipher == nil ? 0 : Int64(RarCipher.padding(for: Int(size % Int64(RarFormat.blockSize))))
        var packedLeft = size + padding
        var plainLeft = size
        var checksum = CRC32()
        var buffer = [UInt8](repeating: 0, count: Self.chunk)

        while packedLeft > 0 {
            // The longest header this part can have decides how much data fits.
            entry.continuesInNext = true
            entry.packedSize = UInt64(packedLeft)
            let headerSize = try encoded(RarFormat.fileHeader(entry)).count
            guard let room = room(after: headerSize), room > 0 else {
                try nextVolume()
                continue
            }
            let part = min(packedLeft, room)
            entry.packedSize = UInt64(part)
            entry.continuesInNext = part < packedLeft

            // The checksum is known only after the data has been read, so the
            // header is written twice: a placeholder now, the real one later.
            let start = volume.size
            try volume.append(try encoded(RarFormat.fileHeader(entry)))
            var partChecksum = CRC32()
            var partLeft = part
            while partLeft > 0 {
                try work.checkpoint()
                let count = Int(min(partLeft, Int64(Self.chunk)))
                let plain = Int(min(plainLeft, Int64(count)))
                try source.read(into: &buffer, count: plain)
                buffer.withUnsafeBytes { checksum.update(UnsafeRawBufferPointer(rebasing: $0[..<plain])) }
                for index in plain..<count { buffer[index] = 0 }
                try stream?.encrypt(&buffer, count: count)
                buffer.withUnsafeBytes { partChecksum.update(UnsafeRawBufferPointer(rebasing: $0[..<count])) }
                try volume.append(buffer, count: count)
                plainLeft -= Int64(plain)
                partLeft -= Int64(count)
                written += Int64(plain)
                onProgress(EngineProgress(fraction: Double(written) / Double(total), currentFile: template.name))
            }
            entry.checksum = entry.continuesInNext ? partChecksum.value : checksum.value
            try volume.overwrite(at: start, with: try encoded(RarFormat.fileHeader(entry)))

            packedLeft -= part
            entry.continuesPrevious = true
            entry.checksum = 0
            if packedLeft > 0 { try nextVolume() }
        }
    }

    // MARK: Volumes

    private var endSize: Int64 { cipher == nil ? 8 : 32 }

    private func fits(_ count: Int) -> Bool {
        guard let limit else { return true }
        return volume.size + Int64(count) + endSize <= limit
    }

    /// Bytes of data that still fit after a header of the given size.
    private func room(after header: Int) -> Int64? {
        guard let limit else { return .max }
        let free = limit - volume.size - Int64(header) - endSize
        // Encrypted parts must end on a block boundary.
        return free / Int64(RarFormat.blockSize) * Int64(RarFormat.blockSize)
    }

    private mutating func startVolume() throws {
        try volume.append(RarFormat.signature)
        if let cipher { try volume.append(RarFormat.encryptionHeader(salt: cipher.salt)) }
        try volume.append(try encoded(RarFormat.mainHeader(volume: limit == nil ? nil : volumeIndex)))
    }

    private mutating func nextVolume() throws {
        try finishVolume(isLast: false)
        volumeIndex += 1
        volume = try Volume(folder + "/" + Self.partName(volumeIndex, digits: digits))
        try startVolume()
    }

    private mutating func finishVolume(isLast: Bool) throws {
        try volume.append(try encoded(RarFormat.endHeader(moreVolumesFollow: !isLast)))
        try volume.close()
    }

    private func encoded(_ header: [UInt8]) throws(ArchiveError) -> [UInt8] {
        guard let cipher else { return header }
        return try cipher.seal(header)
    }

    private static func partName(_ index: Int, digits: Int) -> String {
        let number = String(index + 1)
        return "archive.part" + String(repeating: "0", count: max(0, digits - number.count)) + number + ".rar"
    }
}

/// The archive file being written.
private final class Volume {
    private let path: String
    private let descriptor: Int32
    private var isOpen = true
    private(set) var size: Int64 = 0

    init(_ path: String) throws(ArchiveError) {
        self.path = path
        descriptor = open(path, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC, 0o644)
        guard descriptor >= 0 else { throw PosixFile.failure(path) }
    }

    deinit { if isOpen { _ = systemClose(descriptor) } }

    func append(_ bytes: [UInt8]) throws(ArchiveError) {
        try append(bytes, count: bytes.count)
    }

    func append(_ bytes: [UInt8], count: Int) throws(ArchiveError) {
        try write(bytes, count: count, at: size)
        size += Int64(count)
    }

    func overwrite(at offset: Int64, with bytes: [UInt8]) throws(ArchiveError) {
        try write(bytes, count: bytes.count, at: offset)
    }

    /// Reports errors the system held back, such as a full network disk.
    func close() throws(ArchiveError) {
        isOpen = false
        guard systemClose(descriptor) == 0 else { throw PosixFile.failure(path) }
    }

    private func write(_ bytes: [UInt8], count: Int, at offset: Int64) throws(ArchiveError) {
        var done = 0
        while done < count {
            let result = bytes.withUnsafeBytes {
                pwrite(descriptor, $0.baseAddress! + done, count - done, off_t(offset) + off_t(done))
            }
            if result < 0, errno == EINTR { continue }
            guard result > 0 else { throw PosixFile.failure(path) }
            done += result
        }
    }
}

/// A file being packed.
private final class SourceFile {
    private let path: String
    private let descriptor: Int32

    init(_ path: String) throws(ArchiveError) {
        self.path = path
        descriptor = open(path, O_RDONLY | O_CLOEXEC)
        guard descriptor >= 0 else { throw .cannotRead(path) }
    }

    deinit { _ = systemClose(descriptor) }

    /// Reads exactly `count` bytes. Fewer means the file shrank under our hands.
    func read(into buffer: inout [UInt8], count: Int) throws(ArchiveError) {
        var done = 0
        while done < count {
            let result = buffer.withUnsafeMutableBytes { systemRead(descriptor, $0.baseAddress! + done, count - done) }
            if result < 0, errno == EINTR { continue }
            guard result >= 0 else { throw .cannotRead(path) }
            guard result > 0 else { throw .fileChanged(path) }
            done += result
        }
    }
}

// Inside a class with its own `close` and `read` the system calls need another name.
private func systemClose(_ descriptor: Int32) -> Int32 { close(descriptor) }

private func systemRead(_ descriptor: Int32, _ buffer: UnsafeMutableRawPointer, _ count: Int) -> Int {
    read(descriptor, buffer, count)
}
