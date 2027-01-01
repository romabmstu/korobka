import Foundation
import KorobkaCore

/// Removed with the operation that needed it, so nothing is left after an error.
struct WorkFolder {
    let path: String

    /// On the same volume as the result, which is then renamed rather than copied.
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
        do {
            try FileManager.default.removeItem(atPath: path)
        } catch {
            // An archive may contain read-only folders.
            Self.open(path)
            try? FileManager.default.removeItem(atPath: path)
        }
    }

    private static func open(_ folder: String) {
        chmod(folder, 0o700)
        for name in PosixFile.names(in: folder) ?? [] {
            let path = folder + "/" + name
            if PosixFile.info(path, followingLinks: false)?.kind == .directory { open(path) }
        }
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

    static func move(_ path: String, into folder: String, as name: String) throws(ArchiveError) -> URL {
        var candidate = name
        var number = 2
        while try !PosixFile.move(path, to: folder + "/" + candidate) {
            candidate = WindowsNames.numbered(name, number)
            number += 1
        }
        return URL(fileURLWithPath: folder + "/" + candidate)
    }
}

extension String {
    func trimmingSuffix(_ suffix: String) -> String {
        hasSuffix(suffix) && count > suffix.count ? String(dropLast(suffix.count)) : self
    }
}
