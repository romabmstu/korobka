import Foundation
import KorobkaCore

/// `id` tells the list when to reload without comparing the nodes.
struct FileTree: Sendable {
    let id = UUID()
    let nodes: [ArchiveNode]
    /// Path in the archive to the name on disk, for renamed files.
    let originalNames: [String: String]
    let fileCount: Int
    let size: Int64

    init() {
        self.init(nodes: [], fileCount: 0, size: 0)
    }

    init(nodes: [ArchiveNode], originalNames: [String: String] = [:], fileCount: Int, size: Int64) {
        self.nodes = nodes
        self.originalNames = originalNames
        self.fileCount = fileCount
        self.size = size
    }

    init(_ contents: ArchiveContents) {
        self.init(
            nodes: ArchiveNode.tree(from: contents.entries), fileCount: contents.fileCount, size: contents.totalSize)
    }

    init(_ plan: PackingPlan) {
        let entries = plan.items.map {
            ArchiveEntry(path: $0.path, isDirectory: $0.isDirectory, size: $0.size, modified: $0.modified)
        }
        let names = plan.visibleRenames.map { ($0.path, $0.original) }
        self.init(
            nodes: ArchiveNode.tree(from: entries),
            originalNames: Dictionary(names, uniquingKeysWith: { first, _ in first }),
            fileCount: plan.fileCount, size: plan.totalSize)
    }

    var isEmpty: Bool { nodes.isEmpty }

    func matching(_ query: String) -> FileTree {
        var found: [ArchiveNode] = []
        func search(_ nodes: [ArchiveNode]) {
            for node in nodes {
                if found.count >= 1000 { return }
                if node.name.localizedStandardContains(query) { found.append(ArchiveNode(leafOf: node)) }
                search(node.children ?? [])
            }
        }
        search(nodes)
        return FileTree(nodes: found, fileCount: fileCount, size: size)
    }
}
