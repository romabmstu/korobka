import AppKit
import KorobkaCore
import KorobkaEngine

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var toolbox: Toolbox?
    private var windows: [SessionWindowController] = []
    private let settings = SettingsWindowController()
    private var servicesProvider: ServicesProvider?
    private var isStopping = false

    // Files that launched the app arrive before `didFinishLaunching`, so
    // everything they need is ready here.
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = MainMenu.make(target: self)
        toolbox = Toolbox.bundled()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let toolbox else {
            let alert = NSAlert()
            alert.alertStyle = .critical
            alert.messageText = String(localized: "A part of Korobka is missing")
            alert.informativeText = String(localized: "Download Korobka again and replace this copy.")
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        #if DEBUG
            if let folder = Snapshots.folder {
                Task { await Snapshots.run(toolbox, into: folder) }
                return
            }
        #endif
        let provider = ServicesProvider(
            onPack: { [weak self] urls in self?.idleWindow()?.session.startDraft(urls) },
            onQuickZip: { [weak self] urls in self?.quietly { $0.zipAtOnce(urls) } }
        )
        servicesProvider = provider
        NSApp.servicesProvider = provider
        // Picks up the menu items without logging out after an install or update.
        NSUpdateDynamicServices()
        if windows.isEmpty { newWindow() }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        let links = urls.filter { $0.scheme == FinderRequest.scheme }
        links.compactMap { FinderRequest.take($0) }.forEach(perform)
        let files = urls.filter(\.isFileURL)
        if !files.isEmpty { open(files, unpackingAtOnce: Preferences.shared.openAction == .unpack) }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { newWindow() }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !isStopping else { return .terminateCancel }
        guard windows.allSatisfy({ $0.session.work != nil || $0.confirmClosing() }) else { return .terminateCancel }
        guard windows.contains(where: { $0.session.work != nil }) else { return .terminateNow }
        guard ClosingGuard.confirmStopping() else { return .terminateCancel }
        isStopping = true
        windows.forEach { $0.session.close() }
        // Let the engine stop and its temporary files go, then quit for real.
        // Waiting inside AppKit's termination loop would block this very task.
        Task {
            let deadline = ContinuousClock.now + .seconds(5)
            while windows.contains(where: { $0.session.work != nil }), ContinuousClock.now < deadline {
                try? await Task.sleep(for: .milliseconds(50))
            }
            windows.removeAll()
            sender.terminate(nil)
        }
        return .terminateCancel
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    // MARK: Windows

    /// Every archive gets a window; other files go into a new archive together.
    private func open(_ urls: [URL], unpackingAtOnce: Bool = false) {
        guard urls.allSatisfy({ ArchiveNaming.isArchive($0) }) else {
            idleWindow()?.session.open(urls)
            return
        }
        // Parts of one archive are still one archive.
        var opened: Set<URL> = []
        for url in urls.map(ArchiveNaming.firstVolume) where opened.insert(url).inserted {
            if unpackingAtOnce {
                quietly { $0.open([url], unpackingAtOnce: true) }
            } else {
                idleWindow()?.session.open([url])
            }
        }
    }

    /// A choice in the Finder's context menu.
    private func perform(_ request: FinderRequest) {
        let urls = request.paths.map { URL(fileURLWithPath: $0) }
        switch request.command {
        case .newArchive: idleWindow()?.session.startDraft(urls)
        case .zip: quietly { $0.zipAtOnce(urls) }
        case .open: open(urls)
        case .unpack: open(urls, unpackingAtOnce: true)
        }
    }

    /// Work that needs no window. One appears only if it takes a while, asks
    /// for a password or fails; otherwise the result simply shows up in the Finder.
    private func quietly(_ start: (Session) -> Void) {
        guard let controller = makeWindow(isShown: false) else { return }
        start(controller.session)
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            if windows.contains(where: { $0 === controller }) { controller.show(after: nil) }
        }
    }

    /// A window that is free to take new files, brought to the front.
    private func idleWindow() -> SessionWindowController? {
        if let idle = windows.last(where: { $0.session.isIdle }) {
            idle.show(after: nil)
            return idle
        }
        return makeWindow()
    }

    @discardableResult
    private func makeWindow(isShown: Bool = true) -> SessionWindowController? {
        guard let toolbox else { return nil }
        let session = Session(toolbox: toolbox)
        session.openElsewhere = { [weak self] in self?.open($0) }
        let controller = SessionWindowController(session: session) { [weak self] closed in
            self?.forget(closed)
        }
        let previous = windows.last
        windows.append(controller)
        if isShown { controller.show(after: previous) }
        return controller
    }

    private func forget(_ closed: SessionWindowController) {
        windows.removeAll { $0 === closed }
        // Without a window ever shown, AppKit does not notice the last one going.
        if windows.isEmpty, NSApp.windows.allSatisfy({ !$0.isVisible }) { NSApp.terminate(nil) }
    }

    // MARK: Menu actions

    @objc func newWindow() { makeWindow() }

    @objc func showSettings() { settings.show() }

    @objc func openFiles() {
        FilePanels.chooseAnything { [weak self] in self?.open($0) }
    }

    @objc func openProjectPage() {
        if let url = URL(string: "https://github.com/romabmstu/korobka") { NSWorkspace.shared.open(url) }
    }
}
