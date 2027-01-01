import Cocoa
import FinderSync
import KorobkaCore

/// Runs sandboxed in a process of its own: records the selection and opens the app.
final class FinderMenu: FIFinderSync {
    override init() {
        super.init()
        // Everywhere, not just in a synchronized folder.
        FIFinderSyncController.default().directoryURLs = [URL(fileURLWithPath: "/")]
    }

    override func menu(for kind: FIMenuKind) -> NSMenu? {
        guard kind == .contextualMenuForItems else { return nil }
        let names = selection.map(\.lastPathComponent)
        let commands = FinderRequest.commands(for: names)
        guard !commands.isEmpty else { return nil }

        let menu = NSMenu(title: "")
        for command in commands {
            let item = NSMenuItem(title: title(of: command), action: action(of: command), keyEquivalent: "")
            item.image = NSImage(systemSymbolName: "archivebox", accessibilityDescription: nil)
            menu.addItem(item)
        }
        return menu
    }

    private var selection: [URL] { FIFinderSyncController.default().selectedItemURLs() ?? [] }

    private func title(of command: FinderRequest.Command) -> String {
        switch command {
        case .newArchive: return NSLocalizedString("New Archive in Korobka…", comment: "")
        case .zip: return NSLocalizedString("Compress to ZIP with Korobka", comment: "")
        case .open: return NSLocalizedString("Open in Korobka", comment: "")
        case .unpack: return NSLocalizedString("Unpack with Korobka", comment: "")
        }
    }

    /// The Finder copies the menu and keeps only the selectors.
    private func action(of command: FinderRequest.Command) -> Selector {
        switch command {
        case .newArchive: return #selector(startArchive)
        case .zip: return #selector(zipSelection)
        case .open: return #selector(openSelection)
        case .unpack: return #selector(unpackSelection)
        }
    }

    @objc func startArchive(_ sender: AnyObject?) { send(.newArchive) }
    @objc func zipSelection(_ sender: AnyObject?) { send(.zip) }
    @objc func openSelection(_ sender: AnyObject?) { send(.open) }
    @objc func unpackSelection(_ sender: AnyObject?) { send(.unpack) }

    private func send(_ command: FinderRequest.Command) {
        let paths = selection.map(\.path)
        guard !paths.isEmpty else { return }
        do {
            let link = try FinderRequest(command, paths: paths).save()
            // The copy of the app this extension belongs to.
            let app = Bundle.main.bundleURL
                .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            NSWorkspace.shared.open([link], withApplicationAt: app, configuration: .init()) { _, error in
                guard let error else { return }
                NSLog("Korobka did not open: %@", error.localizedDescription)
                FinderRequest.take(link)
            }
        } catch {
            NSLog("The command was not passed on: %@", error.localizedDescription)
        }
    }
}
