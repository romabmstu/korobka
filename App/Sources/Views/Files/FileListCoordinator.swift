import AppKit
import KorobkaCore
import UniformTypeIdentifiers

/// Data source and delegate of the table of files.
@MainActor
final class FileListCoordinator: NSObject {
    let outline = FileOutlineView()
    var actions: FileListActions?
    var selectionChanged: (Set<String>) -> Void = { _ in }

    private var files = FileTree()
    private var rows: [FileRow] = []
    private var order = FileOrder()
    private var showsParents = false
    private var expanded: Set<String> = []
    /// Our own changes must not come back as the user's.
    private var isUpdating = false

    private static let name = NSUserInterfaceItemIdentifier("name")
    private static let size = NSUserInterfaceItemIdentifier("size")

    override init() {
        super.init()
        addColumn(Self.name, String(localized: "Name"), width: 320, minimum: 160)
        addColumn(Self.size, String(localized: "Size"), width: 84, minimum: 70)
        outline.outlineTableColumn = outline.tableColumns[0]
        outline.tableColumns[1].headerCell.alignment = .right
        outline.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        outline.style = .inset
        outline.rowHeight = 24
        outline.indentationPerLevel = 16
        outline.autoresizesOutlineColumn = false
        outline.allowsColumnReordering = false
        outline.allowsMultipleSelection = true
        outline.setDraggingSourceOperationMask(.copy, forLocal: false)
        outline.setDraggingSourceOperationMask([], forLocal: true)
        outline.dataSource = self
        outline.delegate = self
        outline.target = self
        outline.doubleAction = #selector(doubleClicked)
        outline.onKey = { [weak self] in self?.handle($0) ?? false }
        let menu = NSMenu()
        menu.delegate = self
        outline.menu = menu
    }

    private func addColumn(_ id: NSUserInterfaceItemIdentifier, _ title: String, width: CGFloat, minimum: CGFloat) {
        let column = NSTableColumn(identifier: id)
        column.title = title
        column.width = width
        column.minWidth = minimum
        column.sortDescriptorPrototype = NSSortDescriptor(key: id.rawValue, ascending: id == Self.name)
        outline.addTableColumn(column)
    }

    // MARK: Showing files

    func show(_ files: FileTree, showsParents: Bool) {
        guard files.id != self.files.id else { return }
        let isFirst = self.files.isEmpty
        self.files = files
        self.showsParents = showsParents
        // A lone folder is only a wrapper: show what is in it.
        if isFirst, files.nodes.count == 1, expanded.isEmpty { expanded = [files.nodes[0].id] }
        reload()
    }

    func select(_ paths: Set<String>) {
        guard paths != selectedPaths else { return }
        isUpdating = true
        defer { isUpdating = false }
        let indexes = (0..<outline.numberOfRows).filter { index in
            (outline.item(atRow: index) as? FileRow).map { paths.contains($0.node.id) } ?? false
        }
        outline.selectRowIndexes(IndexSet(indexes), byExtendingSelection: false)
    }

    private func reload() {
        isUpdating = true
        defer { isUpdating = false }
        rows = FileRow.rows(files.nodes, order)
        outline.reloadData()
        expand(rows)
    }

    private func expand(_ rows: [FileRow]) {
        guard !expanded.isEmpty else { return }
        for row in rows where expanded.contains(row.node.id) {
            outline.expandItem(row)
            expand(row.children)
        }
    }

    private var selectedPaths: Set<String> {
        Set(outline.selectedRowIndexes.compactMap { (outline.item(atRow: $0) as? FileRow)?.node.id })
    }

    // MARK: Actions

    private var selectedNode: ArchiveNode? {
        outline.numberOfSelectedRows == 1 ? (outline.item(atRow: outline.selectedRow) as? FileRow)?.node : nil
    }

    @objc private func doubleClicked() {
        guard let row = outline.item(atRow: outline.clickedRow) as? FileRow else { return }
        if row.node.isDirectory { toggle(row) } else { actions?.open(row.node) }
    }

    private func toggle(_ row: FileRow) {
        if outline.isItemExpanded(row) {
            outline.animator().collapseItem(row)
        } else {
            outline.animator().expandItem(row)
        }
    }

    private func handle(_ key: FileOutlineView.Key) -> Bool {
        switch key {
        case .space:
            guard let node = selectedNode, !node.isDirectory else { return false }
            actions?.quickLook(node)
        case .delete:
            guard let remove = actions?.remove, !selectedPaths.isEmpty else { return false }
            remove(selectedPaths)
        }
        return true
    }

    /// A right click acts on the selection or, outside of it, on the row under
    /// the pointer.
    private var clickedPaths: Set<String> {
        let clicked = outline.clickedRow
        guard clicked >= 0, let row = outline.item(atRow: clicked) as? FileRow else { return [] }
        return outline.selectedRowIndexes.contains(clicked) ? selectedPaths : [row.node.id]
    }

    @objc private func openClicked() { clickedNode.map { actions?.open($0) } }
    @objc private func quickLookClicked() { clickedNode.map { actions?.quickLook($0) } }
    @objc private func unpackClicked() { actions?.unpack?(clickedPaths) }
    @objc private func removeClicked() { actions?.remove?(clickedPaths) }

    private var clickedNode: ArchiveNode? { (outline.item(atRow: outline.clickedRow) as? FileRow)?.node }
}

// MARK: - Data

extension FileListCoordinator: NSOutlineViewDataSource {
    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        (item as? FileRow)?.children.count ?? rows.count
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        (item as? FileRow)?.children[index] ?? rows[index]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        (item as? FileRow)?.node.children?.isEmpty == false
    }

    func outlineView(_ outlineView: NSOutlineView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
        guard let descriptor = outlineView.sortDescriptors.first,
            let key = descriptor.key.flatMap(FileOrder.Key.init(rawValue:))
        else { return }
        order = FileOrder(key: key, isAscending: descriptor.ascending)
        let selected = selectedPaths
        reload()
        select(selected)
    }

    func outlineView(_ outlineView: NSOutlineView, pasteboardWriterForItem item: Any) -> (any NSPasteboardWriting)? {
        guard let node = (item as? FileRow)?.node, let source = actions?.drag(node) else { return nil }
        return FilePromise.provider(for: source)
    }
}

// MARK: - Appearance

extension FileListCoordinator: NSOutlineViewDelegate {
    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let node = (item as? FileRow)?.node, let id = tableColumn?.identifier else { return nil }
        if id == Self.size {
            let cell = outlineView.makeView(withIdentifier: id, owner: nil) as? SizeCell ?? SizeCell(id)
            cell.show(node)
            return cell
        }
        let cell = outlineView.makeView(withIdentifier: id, owner: nil) as? NameCell ?? NameCell(id)
        cell.show(node, note: note(for: node))
        return cell
    }

    private func note(for node: ArchiveNode) -> String? {
        if showsParents {
            return node.id.lastIndex(of: "/").map { String(node.id[..<$0]) }
        }
        return files.originalNames[node.id].map { String(localized: "instead of “\($0)”") }
    }

    func outlineViewSelectionDidChange(_ notification: Notification) {
        guard !isUpdating else { return }
        selectionChanged(selectedPaths)
    }

    func outlineViewItemDidExpand(_ notification: Notification) {
        guard let row = notification.userInfo?["NSObject"] as? FileRow else { return }
        expanded.insert(row.node.id)
    }

    func outlineViewItemDidCollapse(_ notification: Notification) {
        guard let row = notification.userInfo?["NSObject"] as? FileRow else { return }
        expanded.remove(row.node.id)
    }
}

// MARK: - Menu

extension FileListCoordinator: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let paths = clickedPaths
        guard !paths.isEmpty else { return }
        if paths.count == 1, clickedNode?.isDirectory == false {
            add(String(localized: "Open"), #selector(openClicked), to: menu)
            add(String(localized: "Quick Look"), #selector(quickLookClicked), to: menu)
        }
        if actions?.unpack != nil {
            if !menu.items.isEmpty { menu.addItem(.separator()) }
            add(String(localized: "Unpack Selected"), #selector(unpackClicked), to: menu)
        }
        if actions?.remove != nil {
            if !menu.items.isEmpty { menu.addItem(.separator()) }
            add(String(localized: "Remove from the List"), #selector(removeClicked), to: menu)
        }
    }

    private func add(_ title: String, _ action: Selector, to menu: NSMenu) {
        menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
    }
}
