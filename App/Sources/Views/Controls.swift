import AppKit
import KorobkaCore
import SwiftUI

/// A label on the left, a control on the right.
struct OptionRow<Control: View>: View {
    private let title: LocalizedStringKey
    private let control: Control

    init(_ title: LocalizedStringKey, @ViewBuilder control: () -> Control) {
        self.title = title
        self.control = control()
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .lineLimit(1)
                .fixedSize()
            Spacer(minLength: 0)
            control
        }
    }
}

/// A short explanation under a control.
struct Note: View {
    enum Tone { case plain, problem }

    private let text: LocalizedStringKey
    private let tone: Tone

    init(_ text: LocalizedStringKey, tone: Tone = .plain) {
        self.text = text
        self.tone = tone
    }

    var body: some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(tone == .plain ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red))
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A button as wide as the panel, so no label is ever cut.
struct WideButton: View {
    private let title: LocalizedStringKey
    private let isProminent: Bool
    private let action: () -> Void

    init(_ title: LocalizedStringKey, isProminent: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.isProminent = isProminent
        self.action = action
    }

    var body: some View {
        if isProminent {
            button.buttonStyle(.borderedProminent)
        } else {
            button.buttonStyle(.bordered)
        }
    }

    private var button: some View {
        Button(action: action) {
            Text(title).frame(maxWidth: .infinity)
        }
    }
}

/// Says that the password is on the clipboard: nothing else on screen changes.
struct CopyPasswordButton: View {
    let model: ArchiveModel
    @State private var isCopied = false

    var body: some View {
        WideButton(isCopied ? "Password Copied" : "Copy Password") {
            model.copyPassword()
            isCopied = true
        }
        .task(id: isCopied) {
            guard isCopied else { return }
            try? await Task.sleep(for: .seconds(2))
            isCopied = false
        }
    }
}

/// Where the result goes: next to the original, a usual place or anywhere else.
struct FolderMenu: View {
    @Binding var folder: URL
    /// The folder the files or the archive came from.
    let home: URL?

    var body: some View {
        Menu {
            ForEach(places, id: \.self) { place in
                Button(place.displayName) { folder = place }
            }
            Divider()
            Button("Choose…") { FilePanels.chooseFolder(startingAt: folder) { folder = $0 } }
        } label: {
            Text(verbatim: folder.displayName)
        }
        .frame(maxWidth: 160, alignment: .trailing)
        .fixedSize(horizontal: false, vertical: true)
        .help(folder.path)
    }

    private var places: [URL] {
        var seen: Set<String> = []
        return [home, .desktopDirectory, .downloadsDirectory, .documentsDirectory].compactMap { $0 }
            .filter { seen.insert($0.standardizedFileURL.path).inserted }
    }
}

extension View {
    /// Runs `action` whenever the user comes back to the app, for example from
    /// System Settings.
    func followsActivation(_ action: @escaping @MainActor () -> Void) -> some View {
        onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            action()
        }
    }
}

// MARK: - Password

/// Password for a new archive. Readable from the start: a typo here would lock
/// the files for good.
struct NewPasswordField: View {
    @Bindable var draft: DraftModel
    @State private var isVisible = true
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Group {
                    if isVisible {
                        TextField("Password", text: $draft.password)
                    } else {
                        SecureField("Password", text: $draft.password)
                    }
                }
                .textFieldStyle(.roundedBorder)
                .focused($isFocused)
                Button(isVisible ? "Hide Password" : "Show Password", systemImage: isVisible ? "eye.slash" : "eye") {
                    isVisible.toggle()
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help(isVisible ? "Hide Password" : "Show Password")
            }
            if draft.password.isEmpty {
                Button("Create a strong password") { draft.generatePassword() }
                    .buttonStyle(.link)
                    .font(.callout)
            }
        }
        .task {
            guard draft.password.isEmpty else { return }
            // Asked for right away, the focus goes to the first field instead,
            // and the password ends up in the archive's name.
            try? await Task.sleep(for: .milliseconds(60))
            isFocused = true
        }
    }
}

/// Password of an existing archive.
struct PasswordPrompt: View {
    @Bindable var model: ArchiveModel
    let submit: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        SecureField("Password", text: $model.password)
            .textFieldStyle(.roundedBorder)
            .multilineTextAlignment(.leading)
            .focused($isFocused)
            .onSubmit { if !model.password.isEmpty { submit() } }
            .task {
                try? await Task.sleep(for: .milliseconds(60))
                isFocused = true
            }
            .onChange(of: model.passwordRequests) { isFocused = true }
    }
}

@MainActor
enum Clipboard {
    /// Clipboard managers that respect the convention will not keep the password.
    static func copySecret(_ text: String) {
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        item.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([item])
    }
}

// MARK: - Files

extension View {
    /// Takes files dropped anywhere on this part of the window.
    func acceptsFiles() -> some View { modifier(FileDrop()) }
}

private struct FileDrop: ViewModifier {
    @Environment(Session.self) private var session
    @State private var isTargeted = false

    func body(content: Content) -> some View {
        content
            .contentShape(.rect)
            .dropDestination(for: URL.self) { urls, _ in
                guard session.work == nil, urls.contains(where: \.isFileURL) else { return false }
                session.open(urls)
                return true
            } isTargeted: {
                isTargeted = $0
            }
            .overlay {
                if isTargeted, session.work == nil {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(.tint, lineWidth: 3)
                        .padding(6)
                        .allowsHitTesting(false)
                }
            }
    }
}

@MainActor
enum FilePanels {
    static func chooseAnything(_ use: @escaping @MainActor ([URL]) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.message = String(localized: "Choose files to pack or an archive to open")
        show(panel) { use(panel.urls) }
    }

    static func chooseFolder(startingAt folder: URL, _ use: @escaping @MainActor (URL) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = folder
        panel.prompt = String(localized: "Choose")
        show(panel) { if let url = panel.url { use(url) } }
    }

    private static func show(_ panel: NSOpenPanel, _ use: @escaping @MainActor () -> Void) {
        if panel.runModal() == .OK { use() }
    }
}

extension URL {
    /// The name the Finder shows, such as «Загрузки» for Downloads.
    var displayName: String { FileManager.default.displayName(atPath: path) }
}

extension Int64 {
    var fileSize: String { formatted(.byteCount(style: .file)) }
}
