import Foundation
import KorobkaCore

/// Checks unpacked files before they leave the work folder, without relying on
/// the checks in the engine.
struct UnpackedTree {
    private let root: String
    private let quarantine: Quarantine?
    private(set) var removedLinks = 0

    /// - Parameter root: the file or folder about to be moved to the user.
    init(_ root: String, quarantine: Quarantine?) {
        self.root = root
        self.quarantine = quarantine
    }

    mutating func secure() throws(ArchiveError) {
        try secure(root)
    }

    private mutating func secure(_ path: String) throws(ArchiveError) {
        guard let info = PosixFile.info(path, followingLinks: false) else { return }
        switch info.kind {
        case .directory:
            // Otherwise the files in an unreadable folder would escape the checks.
            chmod(path, mode_t(info.mode & 0o777 | 0o700))
            try quarantine?.apply(to: path)
            guard let names = PosixFile.names(in: path) else { throw .cannotRead(path) }
            for name in names { try secure(path + "/" + name) }
        case .file:
            let mode = info.mode & 0o777
            if mode != info.mode & 0o7777 { chmod(path, mode_t(mode)) }
            try quarantine?.apply(to: path)
        case .link:
            try secureLink(path)
        case .other:
            unlink(path)
        }
    }

    private mutating func secureLink(_ path: String) throws(ArchiveError) {
        let folder = (path as NSString).deletingLastPathComponent
        guard path != root, let target = PosixFile.linkTarget(path), let real = resolve(target, from: folder) else {
            unlink(path)
            removedLinks += 1
            return
        }
        guard target.hasPrefix("/") else { return }
        // The engine rewrites absolute links to point into the work folder, which is
        // about to be renamed.
        unlink(path)
        let up = components(of: folder).map { _ in ".." }
        try PosixFile.makeLink(at: path, to: (up + real).joined(separator: "/"))
    }

    /// Follows a link the way the kernel does. Comparing paths as text is not enough:
    /// in `a/b/..`, `b` may be a link itself.
    ///
    /// - Returns: the target relative to `root`, or `nil` if the way there leaves
    ///   `root`, never ends or, for an absolute link, leads nowhere.
    private func resolve(_ target: String, from folder: String) -> [String]? {
        var current = components(of: folder)
        var pending: [Substring] = []
        var jumps = 0

        func follow(_ target: String) -> Bool {
            jumps += 1
            guard jumps <= 40 else { return false }
            var path = Substring(target)
            if target.hasPrefix("/") {
                guard target.hasPrefix(root + "/") else { return false }
                path = target.dropFirst(root.count)
                current = []
            }
            pending = path.split(separator: "/") + pending
            return true
        }

        guard follow(target) else { return nil }
        while !pending.isEmpty {
            let part = pending.removeFirst()
            if part == "." { continue }
            if part == ".." {
                guard current.popLast() != nil else { return nil }
                continue
            }
            let next = current + [String(part)]
            if let inner = PosixFile.linkTarget(([root] + next).joined(separator: "/")) {
                guard follow(inner) else { return nil }
            } else {
                current = next
            }
        }
        if target.hasPrefix("/"), !PosixFile.exists(([root] + current).joined(separator: "/")) { return nil }
        return current
    }

    private func components(of folder: String) -> [String] {
        folder.dropFirst(root.count).split(separator: "/").map(String.init)
    }
}
