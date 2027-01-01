import AppKit
import KorobkaCore
import KorobkaEngine

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var toolbox: Toolbox?
    private var windows: [SessionWindowController] = []
    private let settings = SettingsWindowController()
    private let updates = Updates.shared
    private var servicesProvider: ServicesProvider?
    private var isStopping = false

    // Open events for the files that launched the app come before
    // `applicationDidFinishLaunching`.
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
        // Refreshes the Services menu after an install or update.
        NSUpdateDynamicServices()
        if windows.isEmpty { newWindow() }
        updates.start()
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

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        quitWithoutWindows()
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !isStopping else { return .terminateCancel }
        let isWorking = windows.contains { $0.session.work != nil }
        guard windows.allSatisfy({ $0.session.work != nil || $0.confirmClosing() }),
            !isWorking || ClosingGuard.confirmStopping()
        else {
            updates.cancelRestart()
            return .terminateCancel
        }
        guard isWorking else { return .terminateNow }
        isStopping = true
        windows.forEach { $0.session.close() }
        // Not `.terminateLater`: its modal loop would block this task.
        Task {
            let deadline = ContinuousClock.now + .seconds(5)
            while windows.contains(where: { $0.session.work != nil }), ContinuousClock.now < deadline {
                try? await Task.sleep(for: .milliseconds(50))
            }
            windows.removeAll()
            isStopping = false
            sender.terminate(nil)
        }
        return .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        updates.installOnQuit()
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    // MARK: Windows

    private func open(_ urls: [URL], unpackingAtOnce: Bool = false) {
        guard urls.allSatisfy({ ArchiveNaming.isArchive($0) }) else {
            idleWindow()?.session.open(urls)
            return
        }
        var opened: Set<URL> = []
        for url in urls.map(ArchiveNaming.firstVolume) where opened.insert(url).inserted {
            if unpackingAtOnce {
                quietly { $0.open([url], unpackingAtOnce: true) }
            } else {
                idleWindow()?.session.open([url])
            }
        }
    }

    private func perform(_ request: FinderRequest) {
        let urls = request.paths.map { URL(fileURLWithPath: $0) }
        switch request.command {
        case .newArchive: idleWindow()?.session.startDraft(urls)
        case .zip: quietly { $0.zipAtOnce(urls) }
        case .open: open(urls)
        case .unpack: open(urls, unpackingAtOnce: true)
        }
    }

    /// Runs without a window. One appears if the work takes longer than a moment,
    /// needs a password or fails.
    private func quietly(_ start: (Session) -> Void) {
        guard let controller = makeWindow(isShown: false) else { return }
        start(controller.session)
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            if windows.contains(where: { $0 === controller }) { controller.show(after: nil) }
        }
    }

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
        // `applicationShouldTerminateAfterLastWindowClosed` is not called when no
        // window has ever been visible.
        if windows.isEmpty { quitWithoutWindows() }
    }

    private func quitWithoutWindows() {
        Task {
            await updates.settle()
            if windows.isEmpty, NSApp.windows.allSatisfy({ !$0.isVisible }) { NSApp.terminate(nil) }
        }
    }

    // MARK: Menu actions

    @objc func newWindow() { makeWindow() }

    @objc func showSettings() { settings.show() }

    @objc func checkForUpdates() {
        settings.show()
        updates.check()
    }

    @objc func openFiles() {
        FilePanels.chooseAnything { [weak self] in self?.open($0) }
    }

    @objc func openLink(_ sender: NSMenuItem) {
        if let url = sender.representedObject as? URL { NSWorkspace.shared.open(url) }
    }
}
