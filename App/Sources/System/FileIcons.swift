import AppKit
import KorobkaCore
import UniformTypeIdentifiers

/// System icons by file extension. The files themselves may exist only inside
/// an archive, or not yet.
@MainActor
enum FileIcons {
    private static var cache: [String: NSImage] = [:]

    static func icon(for node: ArchiveNode) -> NSImage {
        let fileExtension = (node.name as NSString).pathExtension
        guard node.isDirectory else { return icon(forExtension: fileExtension) }
        // "Report.app" is a folder on disk but not for people.
        let package = UTType(filenameExtension: fileExtension, conformingTo: .package)
        return icon("/" + fileExtension.lowercased(), package.flatMap { $0.isDeclared ? $0 : nil } ?? .folder)
    }

    static func icon(forExtension fullExtension: String) -> NSImage {
        // The system knows "gz" but not "tar.gz".
        let fileExtension = fullExtension.split(separator: ".").last.map(String.init) ?? ""
        return icon(fileExtension.lowercased(), UTType(filenameExtension: fileExtension) ?? .data)
    }

    private static func icon(_ key: String, _ type: UTType) -> NSImage {
        if let icon = cache[key] { return icon }
        let icon = NSWorkspace.shared.icon(for: type)
        cache[key] = icon
        return icon
    }
}
