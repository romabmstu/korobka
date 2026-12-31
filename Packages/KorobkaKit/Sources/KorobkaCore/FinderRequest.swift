import Foundation

/// A command chosen in the Finder's context menu.
///
/// The menu lives in an extension, a separate sandboxed process that can
/// neither pack files nor call the app directly. It leaves the command in a
/// private folder and opens a link with nothing but a random number. A web page
/// can open such a link too, but it cannot leave a command, so nothing happens.
public struct FinderRequest: Codable, Sendable, Equatable {
    public enum Command: String, Codable, Sendable, CaseIterable {
        /// Show the files in a window and ask how to pack them.
        case newArchive
        /// Pack them into a ZIP right away.
        case zip
        /// Show what is inside the archives.
        case open
        /// Unpack them right away.
        case unpack
    }

    public let command: Command
    public let paths: [String]

    public init(_ command: Command, paths: [String]) {
        self.command = command
        self.paths = paths
    }

    /// What makes sense for the selected files. The first is the most likely.
    public static func commands(for names: [String]) -> [Command] {
        guard !names.isEmpty else { return [] }
        return names.allSatisfy(ArchiveFileName.isArchive) ? [.unpack, .open] : [.zip, .newArchive]
    }

    // MARK: Passing it on

    public static let scheme = "korobka"
    private static let host = "finder"

    /// The same folder for the app and for the extension, whose own home folder
    /// is inside its sandbox.
    public static var sharedFolder: URL {
        let home = getpwuid(getuid()).map { String(cString: $0.pointee.pw_dir) } ?? NSHomeDirectory()
        return URL(fileURLWithPath: home).appendingPathComponent(
            "Library/Application Support/io.github.romabmstu.Korobka/Finder", isDirectory: true)
    }

    /// Leaves the command in `folder` and returns the link that points to it.
    public func save(in folder: URL = sharedFolder) throws -> URL {
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let id = UUID().uuidString
        try JSONEncoder().encode(self).write(to: Self.file(id, in: folder))
        guard let link = URL(string: "\(Self.scheme)://\(Self.host)/\(id)") else { throw CocoaError(.fileNoSuchFile) }
        return link
    }

    /// Reads the command behind a link and removes it, so that it works once.
    public static func take(_ link: URL, from folder: URL = sharedFolder) -> FinderRequest? {
        guard link.scheme == scheme, link.host == host, link.pathComponents.count == 2,
            let id = UUID(uuidString: link.lastPathComponent)
        else { return nil }
        let file = file(id.uuidString, in: folder)
        defer { try? FileManager.default.removeItem(at: file) }
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(FinderRequest.self, from: data)
    }

    private static func file(_ id: String, in folder: URL) -> URL {
        folder.appendingPathComponent(id + ".json", isDirectory: false)
    }
}
