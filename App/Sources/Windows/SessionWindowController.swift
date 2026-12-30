import AppKit
import SwiftUI

/// One window with its own session, so an archive can be opened while another
/// is still being packed.
@MainActor
final class SessionWindowController: NSObject, NSWindowDelegate {
    let session: Session
    let window: NSWindow
    private let onClose: (SessionWindowController) -> Void

    init(session: Session, onClose: @escaping (SessionWindowController) -> Void) {
        self.session = session
        self.onClose = onClose
        window = NSWindow(contentViewController: NSHostingController(rootView: SessionView().environment(session)))
        super.init()
        window.title = "Korobka"
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.setContentSize(NSSize(width: 540, height: 640))
        window.delegate = self
    }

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
