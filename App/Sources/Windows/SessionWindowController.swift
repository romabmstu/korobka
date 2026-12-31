import AppKit
import KorobkaCore
import SwiftUI

/// One window with its own session, so an archive can be opened while another
/// is still being packed.
@MainActor
final class SessionWindowController: NSObject {
    let session: Session
    let window: NSWindow
    private let inspector: NSSplitViewItem
    private let onClose: (SessionWindowController) -> Void
    private var toolbarKind: ToolbarKind?
    private(set) var searchItem: NSSearchToolbarItem?

    init(session: Session, onClose: @escaping (SessionWindowController) -> Void) {
        self.session = session
        self.onClose = onClose

        let content = NSHostingController(rootView: ContentView().environment(session))
        let panel = NSHostingController(rootView: InspectorView().environment(session))
        content.sizingOptions = []
        panel.sizingOptions = []

        let main = NSSplitViewItem(viewController: content)
        main.minimumThickness = 420
        inspector = NSSplitViewItem(inspectorWithViewController: panel)
        inspector.minimumThickness = Self.panelWidth
        inspector.maximumThickness = Self.panelWidth
        inspector.isCollapsed = true
        inspector.canCollapse = false

        let split = NSSplitViewController()
        split.splitViewItems = [main, inspector]
        window = NSWindow(contentViewController: split)
        super.init()

        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.toolbarStyle = .unified
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.contentMinSize = NSSize(width: 420 + Self.panelWidth, height: 480)
        window.setContentSize(NSSize(width: 840, height: 580))
        window.delegate = self
        session.closeWindow = { [weak self] in self?.window.performClose(nil) }
        follow()
    }

    private static let panelWidth: CGFloat = 288

    func show(after other: SessionWindowController?) {
        if let other {
            window.setFrameTopLeftPoint(
                NSPoint(x: other.window.frame.minX + 28, y: other.window.frame.maxY - 28))
        } else if !window.isVisible {
            window.center()
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    // MARK: Following the session

    /// Runs `refresh` now and after every change of what it has read.
    private func follow() {
        withObservationTracking {
            refresh()
        } onChange: { [weak self] in
            Task { @MainActor in self?.follow() }
        }
    }

    private func refresh() {
        var showsPanel = false
        var files: FileTree?
        switch session.screen {
        case .start:
            use(.start)
            window.title = "Korobka"
            window.representedURL = nil
        case .draft(let draft):
            use(.draft)
            window.title = String(localized: "New Archive")
            window.representedURL = nil
            files = draft.files
            showsPanel = true
        case .archive(let model):
            let isReady = model.contents != nil
            use(isReady ? .archive : .closedArchive)
            window.title = model.url.lastPathComponent
            window.representedURL = model.url
            files = isReady ? model.files : nil
            showsPanel = isReady
        }
        window.subtitle = files.map(Self.summary) ?? ""
        if inspector.isCollapsed == showsPanel {
            if window.isVisible {
                inspector.animator().isCollapsed = !showsPanel
            } else {
                inspector.isCollapsed = !showsPanel
            }
        }
        window.toolbar?.items.forEach { $0.isEnabled = isEnabled($0.itemIdentifier) }
    }

    /// "12 files, 48 MB"
    private static func summary(_ files: FileTree) -> String {
        guard !files.isEmpty else { return "" }
        return String(localized: "\(files.fileCount) files") + ", " + files.size.fileSize
    }

    // MARK: State of the commands

    private var draft: DraftModel? {
        if case .draft(let draft) = session.screen { draft } else { nil }
    }

    private var archive: ArchiveModel? {
        if case .archive(let model) = session.screen { model } else { nil }
    }

    private func isEnabled(_ item: NSToolbarItem.Identifier) -> Bool {
        let isFree = session.work == nil
        return switch item {
        case .remove: isFree && draft?.selection.isEmpty == false
        case .back, .add: isFree
        default: true
        }
    }
}

// MARK: - Toolbar

private enum ToolbarKind: String {
    case start, draft, archive, closedArchive

    var items: [NSToolbarItem.Identifier] {
        switch self {
        case .start: []
        case .draft: [.back, .flexibleSpace, .remove, .add, .inspectorTrackingSeparator]
        case .archive: [.back, .flexibleSpace, .search, .inspectorTrackingSeparator]
        case .closedArchive: [.back]
        }
    }
}

extension NSToolbarItem.Identifier {
    fileprivate static let back = Self("back")
    fileprivate static let add = Self("add")
    fileprivate static let remove = Self("remove")
    fileprivate static let search = Self("search")
}

extension SessionWindowController: NSToolbarDelegate {
    private func use(_ kind: ToolbarKind) {
        guard kind != toolbarKind else { return }
        toolbarKind = kind
        searchItem = nil
        let toolbar = NSToolbar(identifier: "korobka." + kind.rawValue)
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        window.toolbar = toolbar
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarKind?.items ?? []
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarKind?.items ?? []
    }

    func toolbar(
        _ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        switch id {
        case .back:
            let item = button(id, String(localized: "Back"), "chevron.backward", #selector(goBack))
            item.isNavigational = true
            return item
        case .add:
            return button(id, String(localized: "Add Files"), "plus", #selector(addFiles))
        case .remove:
            return button(id, String(localized: "Remove from the List"), "minus", #selector(removeSelected))
        case .search:
            let item = NSSearchToolbarItem(itemIdentifier: id)
            item.searchField.delegate = self
            item.searchField.placeholderString = String(localized: "Find a file")
            item.preferredWidthForSearchField = 180
            searchItem = item
            return item
        default:
            return nil
        }
    }

    private func button(
        _ id: NSToolbarItem.Identifier, _ title: String, _ symbol: String, _ action: Selector
    ) -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: id)
        item.label = title
        item.toolTip = title
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        item.isBordered = true
        item.autovalidates = false
        item.target = self
        item.action = action
        return item
    }
}

extension SessionWindowController: NSSearchFieldDelegate {
    func controlTextDidChange(_ notification: Notification) {
        guard let field = notification.object as? NSSearchField else { return }
        archive?.query = field.stringValue
    }

    /// Return in the search field must not unpack anything.
    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        command == #selector(NSResponder.insertNewline(_:))
    }
}

// MARK: - Commands

/// The window's delegate is a part of the responder chain, so items of the main
/// menu find these methods in the front window.
extension SessionWindowController: NSMenuItemValidation {
    @objc func goBack() { session.goBack() }

    @objc func addFiles() {
        FilePanels.chooseAnything { [weak self] in self?.draft?.add($0) }
    }

    @objc func removeSelected() {
        if let draft { session.remove(draft.selection, from: draft) }
    }

    @objc func createArchive() {
        if let draft { session.create(draft) }
    }

    @objc func unpackAll() {
        if let archive { session.unpack(archive) }
    }

    @objc func unpackSelected() {
        if let archive { session.unpack(archive, selection: archive.selection) }
    }

    @objc func showInFinder() {
        if let archive { NSWorkspace.shared.activateFileViewerSelecting([archive.url]) }
    }

    @objc func findFile() { searchItem?.beginSearchInteraction() }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        let isFree = session.work == nil
        return switch item.action {
        case #selector(addFiles): isFree && draft != nil
        case #selector(createArchive): isFree && draft?.canCreate == true
        case #selector(unpackAll): isFree && archive?.contents != nil
        case #selector(unpackSelected): isFree && archive?.selection.isEmpty == false
        case #selector(showInFinder): archive != nil
        case #selector(findFile): searchItem != nil
        default: true
        }
    }
}

// MARK: - Closing

extension SessionWindowController: NSWindowDelegate {
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard session.work != nil else { return true }
        return QuitGuard.confirmStopping()
    }

    func windowWillClose(_ notification: Notification) {
        session.close()
        // AppKit is still using the window; let it finish before letting go.
        Task { onClose(self) }
    }
}

@MainActor
enum QuitGuard {
    static func confirmStopping() -> Bool {
        let alert = NSAlert()
        alert.messageText = String(localized: "Stop the work in progress?")
        alert.informativeText = String(
            localized: "The unfinished result will be deleted. Your files will not be touched.")
        alert.addButton(withTitle: String(localized: "Continue"))
        alert.addButton(withTitle: String(localized: "Stop"))
        return alert.runModal() == .alertSecondButtonReturn
    }
}
