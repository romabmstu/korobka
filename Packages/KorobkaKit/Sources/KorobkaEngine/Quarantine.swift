import Foundation
import KorobkaCore

/// Gatekeeper checks files with this attribute before they run, so everything
/// unpacked from a downloaded archive must have it.
struct Quarantine {
    private static let name = "com.apple.quarantine"
    private let value: [UInt8]

    init?(of url: URL) {
        #if canImport(Darwin)
            let size = getxattr(url.path, Self.name, nil, 0, 0, XATTR_NOFOLLOW)
            guard size > 0 else { return nil }
            var buffer = [UInt8](repeating: 0, count: size)
            guard getxattr(url.path, Self.name, &buffer, size, 0, XATTR_NOFOLLOW) == size else { return nil }
            value = QuarantineMark.forContents(of: buffer)
        #else
            return nil
        #endif
    }

    /// Fails rather than leave a file unmarked.
    func apply(to path: String) throws(ArchiveError) {
        #if canImport(Darwin)
            if set(on: path) { return }
            // Attributes cannot be set on a read-only file.
            if let mode = PosixFile.info(path, followingLinks: false)?.mode {
                chmod(path, mode_t(mode & 0o777 | 0o200))
                let isSet = set(on: path)
                chmod(path, mode_t(mode & 0o777))
                if isSet { return }
            }
            throw .cannotWrite(path)
        #endif
    }

    #if canImport(Darwin)
        private func set(on path: String) -> Bool {
            setxattr(path, Self.name, value, value.count, 0, XATTR_NOFOLLOW) == 0
        }
    #endif
}
