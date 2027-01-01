import Foundation
import KorobkaCore

/// Foundation decomposes file names ("й" becomes two characters) on their way to
/// the kernel. These calls pass them byte for byte.
enum PosixFile {
    enum Kind { case file, directory, link, other }

    struct Info {
        let kind: Kind
        let size: Int64
        let modified: Date
        let mode: UInt32
        let identity: Identity
    }

    struct Identity: Hashable {
        let device: UInt64
        let inode: UInt64
    }

    static func info(_ path: String, followingLinks: Bool) -> Info? {
        var value = stat()
        guard (followingLinks ? stat(path, &value) : lstat(path, &value)) == 0 else { return nil }
        let kind: Kind =
            switch value.st_mode & S_IFMT {
            case S_IFREG: .file
            case S_IFDIR: .directory
            case S_IFLNK: .link
            default: .other
            }
        #if canImport(Darwin)
            let time = value.st_mtimespec
        #else
            let time = value.st_mtim
        #endif
        return Info(
            kind: kind,
            size: Int64(value.st_size),
            modified: Date(timeIntervalSince1970: Double(time.tv_sec) + Double(time.tv_nsec) / 1e9),
            mode: UInt32(value.st_mode),
            identity: Identity(device: UInt64(truncatingIfNeeded: value.st_dev), inode: UInt64(value.st_ino))
        )
    }

    static func names(in folder: String) -> [String]? {
        guard let stream = opendir(folder) else { return nil }
        defer { closedir(stream) }
        var names: [String] = []
        while let entry = readdir(stream) {
            let name = withUnsafePointer(to: &entry.pointee.d_name) { pointer in
                pointer.withMemoryRebound(to: CChar.self, capacity: MemoryLayout.size(ofValue: pointer.pointee)) {
                    String(cString: $0)
                }
            }
            if name != ".", name != ".." { names.append(name) }
        }
        return names
    }

    static func exists(_ path: String) -> Bool {
        info(path, followingLinks: false) != nil
    }

    static func isReadable(_ path: String) -> Bool {
        access(path, R_OK) == 0
    }

    static func makeDirectory(_ path: String) throws(ArchiveError) {
        guard mkdir(path, 0o755) == 0 else { throw failure(path) }
    }

    static func makeLink(at path: String, to target: String) throws(ArchiveError) {
        guard symlink(target, path) == 0 else { throw failure(path) }
    }

    static func linkTarget(_ path: String) -> String? {
        var buffer = [UInt8](repeating: 0, count: Int(PATH_MAX) + 1)
        let length = buffer.withUnsafeMutableBytes { bytes in
            readlink(path, bytes.bindMemory(to: CChar.self).baseAddress!, bytes.count - 1)
        }
        guard length > 0 else { return nil }
        return String(decoding: buffer[..<length], as: UTF8.self)
    }

    /// Never replaces a file. Returns `false` if the name is taken.
    static func move(_ source: String, to target: String) throws(ArchiveError) -> Bool {
        #if canImport(Darwin)
            if renamex_np(source, target, UInt32(RENAME_EXCL)) == 0 { return true }
            if errno == EEXIST { return false }
            // Not supported on FAT and some network volumes.
            guard errno == ENOTSUP || errno == EINVAL else { throw failure(target) }
        #endif
        guard !exists(target) else { return false }
        guard rename(source, target) == 0 else { throw failure(target) }
        return true
    }

    /// `nil` if there is nothing at the path.
    static func resolved(_ path: String) -> String? {
        guard let real = realpath(path, nil) else { return nil }
        defer { free(real) }
        return String(cString: real)
    }

    static func startsWith(_ signature: [UInt8], _ path: String) -> Bool {
        guard let handle = FileHandle(forReadingAtPath: path) else { return false }
        defer { try? handle.close() }
        guard let head = try? handle.read(upToCount: signature.count) else { return false }
        return head.elementsEqual(signature)
    }

    static func failure(_ path: String) -> ArchiveError {
        errno == ENOSPC ? .noSpace : .cannotWrite(path)
    }
}
