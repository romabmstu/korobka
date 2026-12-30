import AppKit
import KorobkaCore
import UniformTypeIdentifiers

/// System icons by file extension. The files exist only inside the archive.
@MainActor
enum FileIcons {
    private static var cache: [String: NSImage] = [:]

    static func icon(for node: ArchiveNode) -> NSImage {
        let key = node.isDirectory ? "/" : (node.name as NSString).pathExtension.lowercased()
        if let icon = cache[key] { return icon }
        let type = node.isDirectory ? UTType.folder : UTType(filenameExtension: key) ?? .data
        let icon = NSWorkspace.shared.icon(for: type)
        cache[key] = icon
        return icon
    }
}
