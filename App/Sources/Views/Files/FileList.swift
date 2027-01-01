import AppKit
import KorobkaCore
import SwiftUI

/// `nil` removes an action from the menu and the keyboard.
struct FileListActions {
    var open: (ArchiveNode) -> Void
    var quickLook: (ArchiveNode) -> Void
    var unpack: ((Set<String>) -> Void)?
    var remove: ((Set<String>) -> Void)?
    var drag: (ArchiveNode) -> DragSource? = { _ in nil }
}

/// `NSOutlineView` rather than `Table`: it copes with 100,000 rows and supports
/// file promises.
struct FileList: NSViewRepresentable {
    let files: FileTree
    @Binding var selection: Set<String>
    var showsParents = false
    let actions: FileListActions

    func makeCoordinator() -> FileListCoordinator { FileListCoordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = context.coordinator.outline
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.actions = actions
        coordinator.selectionChanged = { selection = $0 }
        coordinator.show(files, showsParents: showsParents)
        coordinator.select(selection)
    }
}

/// Outline views identify items with `isEqual`.
final class FileRow: NSObject {
    let node: ArchiveNode
    private let order: FileOrder
    lazy var children: [FileRow] = Self.rows(node.children ?? [], order)

    private init(_ node: ArchiveNode, _ order: FileOrder) {
        self.node = node
        self.order = order
    }

    static func rows(_ nodes: [ArchiveNode], _ order: FileOrder) -> [FileRow] {
        order.sorted(nodes).map { FileRow($0, order) }
    }

    override func isEqual(_ object: Any?) -> Bool { (object as? FileRow)?.node.id == node.id }
    override var hash: Int { node.id.hashValue }
}

struct FileOrder: Equatable {
    enum Key: String { case name, size }

    var key = Key.name
    var isAscending = true

    func sorted(_ nodes: [ArchiveNode]) -> [ArchiveNode] {
        // `ArchiveNode.tree` sorts this way already.
        if key == .name, isAscending { return nodes }
        return nodes.sorted { first, second in
            if first.isDirectory != second.isDirectory { return first.isDirectory }
            if key == .size, first.size != second.size { return (first.size < second.size) == isAscending }
            let result = first.name.localizedStandardCompare(second.name)
            return result == ((key == .name && !isAscending) ? .orderedDescending : .orderedAscending)
        }
    }
}
