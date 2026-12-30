import AppKit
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
            onPack: { [weak self] urls in self?.idleWindow()?.session.pack(urls) },
            onQuickZip: { [weak self] urls in self?.idleWindow()?.session.packAtOnce(urls) }
        )
        servicesProvider = provider
        NSApp.servicesProvider = provider
        // Picks up the menu items without logging out after an install or update.
        NSUpdateDynamicServices()
        if windows.isEmpty { newWindow() }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        let unpacks = Preferences.shared.openAction == .unpack
        idleWindow()?.session.open(urls, unpackingAtOnce: unpacks)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { newWindow() }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard windows.contains(where: { $0.session.work != nil }) else { return .terminateNow }
        guard !isStopping, QuitGuard.confirmStopping() else { return .terminateCancel }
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

    /// A window that is free to take new files, brought to the front.
    private func idleWindow() -> SessionWindowController? {
        if let idle = windows.last(where: { $0.session.isIdle }) {
            idle.show(after: nil)
            return idle
        }
        return makeWindow()
    }

    @discardableResult
    private func makeWindow() -> SessionWindowController? {
        guard let toolbox else { return nil }
        let controller = SessionWindowController(session: Session(toolbox: toolbox)) { [weak self] closed in
            self?.windows.removeAll { $0 === closed }
        }
        let previous = windows.last
        windows.append(controller)
        controller.show(after: previous)
        return controller
    }

    // MARK: Menu actions

    @objc func newWindow() { makeWindow() }

    @objc func showSettings() { settings.show() }

    @objc func openFiles() {
        FilePanels.chooseAnything { [weak self] urls in self?.idleWindow()?.session.open(urls) }
    }

    @objc func openProjectPage() {
        if let url = URL(string: "https://github.com/romabmstu/korobka") { NSWorkspace.shared.open(url) }
    }
}
