import Foundation
import KorobkaCore

/// A private folder that disappears together with the operation that needed it,
/// so cancelled and failed work leaves nothing behind.
struct WorkFolder {
    let path: String

    /// Hidden folder next to the result: moving the result into place is then a
    /// rename on the same disk, not a second copy.
    init(besideResultIn folder: URL) throws(ArchiveError) {
        path = folder.path + "/.korobka-" + Self.token()
        guard mkdir(path, 0o700) == 0 else {
            throw errno == ENOSPC ? .noSpace : .cannotWrite(folder.path)
        }
    }

    init() throws(ArchiveError) {
        path = NSTemporaryDirectory().trimmingSuffix("/") + "/korobka-" + Self.token()
        guard mkdir(path, 0o700) == 0 else { throw PosixFile.failure(path) }
    }

    func remove() {
        try? FileManager.default.removeItem(atPath: path)
    }

    private static func token() -> String {
        String(UUID().uuidString.prefix(8)).lowercased()
    }
}

enum Placement {
    /// `name.ext`, or `name (2).ext` when that is taken.
    static func freeName(_ base: String, suffixes: [String], in folder: String) -> String {
        var candidate = base
        var number = 2
        while suffixes.contains(where: { PosixFile.exists(folder + "/" + candidate + $0) }) {
            candidate = "\(base) (\(number))"
            number += 1
        }
        return candidate
    }

    /// Moves an item into a folder under a free name and returns where it went.
    static func move(_ path: String, into folder: String, as name: String) throws(ArchiveError) -> URL {
        var candidate = name
        var number = 2
        while PosixFile.exists(folder + "/" + candidate) {
            candidate = WindowsNames.numbered(name, number)
            number += 1
        }
        let target = folder + "/" + candidate
        try PosixFile.move(path, to: target)
        return URL(fileURLWithPath: target)
    }
}

extension String {
    func trimmingSuffix(_ suffix: String) -> String {
        hasSuffix(suffix) && count > suffix.count ? String(dropLast(suffix.count)) : self
    }
}
