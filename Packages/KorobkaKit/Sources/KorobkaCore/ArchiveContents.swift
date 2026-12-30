import Foundation

public struct ArchiveEntry: Sendable, Hashable {
    public let path: String
    public let isDirectory: Bool
    public let size: Int64
    public let modified: Date?
    public let isEncrypted: Bool
    public let isLink: Bool

    public init(
        path: String, isDirectory: Bool, size: Int64, modified: Date? = nil, isEncrypted: Bool = false,
        isLink: Bool = false
    ) {
        self.path = path
        self.isDirectory = isDirectory
        self.size = size
        self.modified = modified
        self.isEncrypted = isEncrypted
        self.isLink = isLink
    }
}

/// One row of the archive's file tree.
public struct ArchiveNode: Sendable, Identifiable, Hashable {
    /// Full path inside the archive.
    public let id: String
    public let name: String
    public let isDirectory: Bool
    public let size: Int64
    public let modified: Date?
    /// `nil` for files, so outline views show no disclosure arrow.
    public let children: [ArchiveNode]?

    init(id: String, name: String, isDirectory: Bool, size: Int64, modified: Date?, children: [ArchiveNode]?) {
        self.id = id
        self.name = name
        self.isDirectory = isDirectory
        self.size = size
        self.modified = modified
        self.children = children
    }

    /// The same row without its contents, for flat lists of search results.
    public init(leafOf node: ArchiveNode) {
        self.init(
            id: node.id, name: node.name, isDirectory: node.isDirectory, size: node.size, modified: node.modified,
            children: nil)
    }

    /// A hostile archive can nest folders tens of thousands deep; past this
    /// level the rest of the path stays in one row.
    private static let maximumDepth = 100

    /// Builds a tree from a flat list. Archives often omit folder entries, so
    /// missing parents are created.
    public static func tree(from entries: [ArchiveEntry]) -> [ArchiveNode] {
        final class Builder {
            var entry: ArchiveEntry?
            var children: [String: Builder] = [:]
        }

        let root = Builder()
        for entry in entries {
            var node = root
            for part in entry.path.split(separator: "/", maxSplits: maximumDepth) {
                let name = String(part)
                if let next = node.children[name] {
                    node = next
                } else {
                    let next = Builder()
                    node.children[name] = next
                    node = next
                }
            }
            if node !== root { node.entry = entry }
        }

        func build(_ builder: Builder, prefix: String) -> [ArchiveNode] {
            builder.children.map { name, child in
                let path = prefix.isEmpty ? name : prefix + "/" + name
                let isDirectory = child.entry?.isDirectory ?? true || !child.children.isEmpty
                let children = isDirectory ? build(child, prefix: path) : nil
                return ArchiveNode(
                    id: path,
                    name: name,
                    isDirectory: isDirectory,
                    size: children?.reduce(0) { $0 + $1.size } ?? child.entry?.size ?? 0,
                    modified: child.entry?.modified,
                    children: children
                )
            }
            .sorted {
                if $0.isDirectory != $1.isDirectory { return $0.isDirectory }
                return $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
        }
        return build(root, prefix: "")
    }
}

public struct ArchiveContents: Sendable {
    /// Engine's name of the format: "zip", "Rar5", "7z", "tar".
    public var type: String
    public var method: String
    public var entries: [ArchiveEntry]
    /// Set for ZIP archives whose names carry no encoding mark.
    public var codePage: CodePage?
    public var windowsReport: ZipReport?
    /// A tar archive inside gzip, xz, bzip2 or zstd.
    public var isCompressedTar: Bool
    public var comment: String?

    public init(
        type: String, method: String, entries: [ArchiveEntry], codePage: CodePage? = nil,
        windowsReport: ZipReport? = nil,
        isCompressedTar: Bool = false, comment: String? = nil
    ) {
        self.type = type
        self.method = method
        self.entries = entries
        self.codePage = codePage
        self.windowsReport = windowsReport
        self.isCompressedTar = isCompressedTar
        self.comment = comment
    }

    public var fileCount: Int { entries.lazy.filter { !$0.isDirectory }.count }
    public var totalSize: Int64 { entries.reduce(0) { $0 + $1.size } }
    public var isEncrypted: Bool { entries.contains(where: \.isEncrypted) }
}
