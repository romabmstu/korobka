import Foundation

/// Passed from the Finder extension to the app.
///
/// The extension is sandboxed, so it saves the command to a private folder and
/// opens a `korobka:` link with its random ID. A web page can open such a link as
/// well, but there will be no command behind it.
public struct FinderRequest: Codable, Sendable, Equatable {
    public enum Command: String, Codable, Sendable, CaseIterable {
        case newArchive
        case zip
        case open
        case unpack
    }

    public let command: Command
    public let paths: [String]

    public init(_ command: Command, paths: [String]) {
        self.command = command
        self.paths = paths
    }

    /// In the order of the menu.
    public static func commands(for names: [String]) -> [Command] {
        guard !names.isEmpty else { return [] }
        return names.allSatisfy(ArchiveFileName.isArchive) ? [.unpack, .open] : [.zip, .newArchive]
    }

    public static let scheme = "korobka"
    private static let host = "finder"

    /// `NSHomeDirectory()` in the extension is its sandbox container.
    public static var sharedFolder: URL {
        let home = getpwuid(getuid()).map { String(cString: $0.pointee.pw_dir) } ?? NSHomeDirectory()
        return URL(fileURLWithPath: home).appendingPathComponent(
            "Library/Application Support/io.github.romabmstu.Korobka/Finder", isDirectory: true)
    }

    /// Returns the link to open.
    public func save(in folder: URL = sharedFolder) throws -> URL {
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let id = UUID().uuidString
        try JSONEncoder().encode(self).write(to: Self.file(id, in: folder))
        guard let link = URL(string: "\(Self.scheme)://\(Self.host)/\(id)") else { throw CocoaError(.fileNoSuchFile) }
        return link
    }

    /// A link works once.
    @discardableResult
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
