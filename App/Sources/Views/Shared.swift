import AppKit
import SwiftUI

/// Fixed strip at the bottom of a window with its main actions.
struct BottomBar<Leading: View, Trailing: View>: View {
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 10) {
            leading
            Spacer(minLength: 12)
            trailing
        }
        .padding(.horizontal, Theme.margin)
        .padding(.vertical, 12)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}

/// "Save to": next to the files, a usual place, or anywhere else.
struct FolderMenu: View {
    @Binding var folder: URL
    let source: URL?

    var body: some View {
        Menu {
            if let source {
                Button("Next to the files") { folder = source }
            }
            Button("Desktop") { folder = .desktopDirectory }
            Button("Downloads") { folder = .downloadsDirectory }
            Divider()
            Button("Choose…") { FilePanels.chooseFolder(startingAt: folder) { folder = $0 } }
        } label: {
            Label {
                Text(verbatim: FileManager.default.displayName(atPath: folder.path))
                    .lineLimit(1)
                    .truncationMode(.middle)
            } icon: {
                Image(systemName: "folder")
            }
        }
        .menuStyle(.borderlessButton)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: 180, alignment: .leading)
        .help("Where to save the archive")
    }
}

/// "12 files · 48 MB"
struct FileSummary: View {
    let count: Int
    let size: Int64

    var body: some View {
        HStack(spacing: 5) {
            Text("\(count) files")
            Text(verbatim: "·").accessibilityHidden(true)
            Text(verbatim: size.fileSize)
        }
        .foregroundStyle(.secondary)
        .monospacedDigit()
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
