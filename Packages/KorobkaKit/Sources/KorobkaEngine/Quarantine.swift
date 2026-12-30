import Foundation

/// The mark macOS puts on downloaded files. Gatekeeper checks marked apps and
/// scripts before they run, so files from a downloaded archive must keep it.
struct Quarantine {
    private static let name = "com.apple.quarantine"
    private let value: [UInt8]

    init?(of url: URL) {
        #if canImport(Darwin)
            let size = getxattr(url.path, Self.name, nil, 0, 0, XATTR_NOFOLLOW)
            guard size > 0 else { return nil }
            var buffer = [UInt8](repeating: 0, count: size)
            guard getxattr(url.path, Self.name, &buffer, size, 0, XATTR_NOFOLLOW) == size else { return nil }
            value = buffer
        #else
            return nil
        #endif
    }

    func apply(to path: String) {
        #if canImport(Darwin)
            _ = setxattr(path, Self.name, value, value.count, 0, XATTR_NOFOLLOW)
        #endif
    }
}
