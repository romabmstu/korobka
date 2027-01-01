import AppKit

@MainActor
enum MainMenu {
    static func make(target: AppDelegate) -> NSMenu {
        let main = NSMenu()
        main.addItem(submenu("Korobka", appMenu(target)))
        main.addItem(submenu(String(localized: "File"), fileMenu(target)))
        main.addItem(submenu(String(localized: "Edit"), editMenu()))
        main.addItem(submenu(String(localized: "Archive"), archiveMenu()))
        let windows = windowMenu()
        main.addItem(submenu(String(localized: "Window"), windows))
        NSApp.windowsMenu = windows
        let help = helpMenu(target)
        main.addItem(submenu(String(localized: "Help"), help))
        NSApp.helpMenu = help
        return main
    }

    private static func appMenu(_ target: AppDelegate) -> NSMenu {
        let menu = NSMenu()
        menu.addItem(
            withTitle: String(localized: "About Korobka"),
            action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        if Updates.shared.isAvailable {
            add(
                String(localized: "Check for Updates…"), #selector(AppDelegate.checkForUpdates), "", to: menu,
                target: target)
        }
        menu.addItem(.separator())
        add(String(localized: "Settings…"), #selector(AppDelegate.showSettings), ",", to: menu, target: target)
        menu.addItem(.separator())
        menu.addItem(
            withTitle: String(localized: "Hide Korobka"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let others = menu.addItem(
            withTitle: String(localized: "Hide Others"),
            action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        others.keyEquivalentModifierMask = [.command, .option]
        menu.addItem(
            withTitle: String(localized: "Show All"),
            action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(
            withTitle: String(localized: "Quit Korobka"),
            action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return menu
    }

    private static func fileMenu(_ target: AppDelegate) -> NSMenu {
        let menu = NSMenu()
        add(String(localized: "New Window"), #selector(AppDelegate.newWindow), "n", to: menu, target: target)
        add(String(localized: "Open…"), #selector(AppDelegate.openFiles), "o", to: menu, target: target)
        menu.addItem(.separator())
        menu.addItem(
            withTitle: String(localized: "Close Window"), action: #selector(NSWindow.performClose(_:)),
            keyEquivalent: "w")
        return menu
    }

    private static func editMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(withTitle: String(localized: "Undo"), action: Selector(("undo:")), keyEquivalent: "z")
        let redo = menu.addItem(withTitle: String(localized: "Redo"), action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        menu.addItem(.separator())
        menu.addItem(withTitle: String(localized: "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        menu.addItem(withTitle: String(localized: "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        menu.addItem(withTitle: String(localized: "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        menu.addItem(
            withTitle: String(localized: "Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        menu.addItem(.separator())
        command(String(localized: "Find a File"), #selector(SessionWindowController.findFile), "f", to: menu)
        return menu
    }

    /// Sent through the responder chain to the key window.
    private static func archiveMenu() -> NSMenu {
        let menu = NSMenu()
        command(String(localized: "Create Archive"), #selector(SessionWindowController.createArchive), "s", to: menu)
        command(String(localized: "Add Files…"), #selector(SessionWindowController.addFiles), "O", to: menu)
        menu.addItem(.separator())
        command(String(localized: "Unpack All"), #selector(SessionWindowController.unpackAll), "u", to: menu)
        command(String(localized: "Unpack Selected"), #selector(SessionWindowController.unpackSelected), "U", to: menu)
        menu.addItem(.separator())
        command(String(localized: "Show in Finder"), #selector(SessionWindowController.showInFinder), "R", to: menu)
        return menu
    }

    private static func command(_ title: String, _ action: Selector, _ key: String, to menu: NSMenu) {
        menu.addItem(withTitle: title, action: action, keyEquivalent: key)
    }

    private static func windowMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(
            withTitle: String(localized: "Minimize"), action: #selector(NSWindow.performMiniaturize(_:)),
            keyEquivalent: "m")
        menu.addItem(
            withTitle: String(localized: "Zoom"), action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        return menu
    }

    private static func helpMenu(_ target: AppDelegate) -> NSMenu {
        let menu = NSMenu()
        let links = [
            (String(localized: "Korobka Website"), "https://romabmstu.github.io/korobka/"),
            (String(localized: "Report a Problem"), "https://github.com/romabmstu/korobka/issues/new/choose"),
            (String(localized: "Support Korobka"), "https://romabmstu.github.io/korobka/#support"),
        ]
        for (title, address) in links {
            add(title, #selector(AppDelegate.openLink), "", to: menu, target: target)
            menu.items.last?.representedObject = URL(string: address)
        }
        return menu
    }

    private static func submenu(_ title: String, _ menu: NSMenu) -> NSMenuItem {
        menu.title = title
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }

    private static func add(_ title: String, _ action: Selector, _ key: String, to menu: NSMenu, target: AppDelegate) {
        menu.addItem(withTitle: title, action: action, keyEquivalent: key).target = target
    }
}
