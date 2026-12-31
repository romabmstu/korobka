import AppKit
import KorobkaCore
import KorobkaEngine
import SwiftUI

/// An archive that was opened: unpack it.
struct ArchiveInspector: View {
    @Environment(Session.self) private var session
    @Bindable var model: ArchiveModel

    var body: some View {
        InspectorPane {
            ArchiveHeading(file: model.url) {
                if let size = model.contents?.totalSize, size > 0 {
                    Text("\(model.fileSize.fileSize), \(size.fileSize) unpacked")
                }
            }
            if model.needsPassword { password }
            OptionRow("Unpack to") {
                FolderMenu(folder: $model.folder, home: model.url.deletingLastPathComponent())
            }
            if let codePage = model.contents?.codePage, codePage != .utf8 {
                OptionRow("Name encoding") {
                    Picker("Name encoding", selection: encoding(codePage)) {
                        ForEach(CodePage.allCases) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 150)
                }
                .help("If the names look wrong, choose another encoding")
            }
            if let trouble { windowsTrouble(trouble) }
            if let result = model.unpacked { UnpackedNote(result: result, folder: model.folder) }
        } buttons: {
            WideButton("Unpack All", isProminent: true) { session.unpack(model) }
                .keyboardShortcut(.defaultAction)
                .disabled(!canUnpack)
            WideButton("Unpack Selected") { session.unpack(model, selection: model.selection) }
                .disabled(!canUnpack || model.selection.isEmpty)
        }
    }

    private var canUnpack: Bool {
        !model.files.isEmpty && !(model.needsPassword && model.password.isEmpty)
    }

    private var password: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Password")
            PasswordPrompt(model: model) { session.continueWithPassword(for: model) }
            if model.passwordWasWrong {
                Note("Wrong password. Check the keyboard layout and Caps Lock.", tone: .problem)
            }
        }
    }

    private func encoding(_ current: CodePage) -> Binding<CodePage> {
        Binding {
            current
        } set: { page in
            Task { await model.load(codePage: page) }
        }
    }

    // MARK: Archives made by macOS

    private var trouble: LocalizedStringKey? {
        guard let problems = model.contents?.windowsReport?.problems else { return nil }
        if problems.contains(.unmarkedNames) {
            return "On Windows, the file names in this archive turn into gibberish."
        }
        if problems.contains(.forbiddenNames) {
            return "Windows cannot unpack some of the files because of their names."
        }
        return nil
    }

    private func windowsTrouble(_ text: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Note(text)
            Button("Create a Fixed Copy") { session.makeReadableCopy(model) }
        }
    }
}

private struct UnpackedNote: View {
    let result: ExtractionResult
    let folder: URL

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Label("Unpacked", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Spacer()
                Button("Show") { NSWorkspace.shared.activateFileViewerSelecting(result.items) }
                    .buttonStyle(.link)
            }
            if !result.damaged.isEmpty {
                Note("\(result.damaged.count) files are damaged and may be incomplete.", tone: .problem)
                    .help(result.damaged.prefix(20).joined(separator: "\n"))
            }
            if result.removedLinks > 0 {
                Note("\(result.removedLinks) links leading outside the archive were removed for safety.")
            }
        }
    }
}

/// An archive that has just been created: send it.
struct CreatedInspector: View {
    @Environment(Session.self) private var session
    let model: ArchiveModel
    let archive: PackedArchive

    var body: some View {
        InspectorPane {
            ArchiveHeading(file: model.url) {
                Text(verbatim: "\(archive.size.fileSize) · \(model.folder.displayName)")
            }
            if archive.isProtected {
                Label("Does not open without the password", systemImage: "lock.fill")
                    .font(.callout)
                    .foregroundStyle(.green)
                    .frame(maxWidth: .infinity)
            }
            if archive.files.count > 1 {
                Note("There are \(archive.files.count) parts. Send them all, the first one opens the archive.")
            }
        } buttons: {
            ShareLink(items: archive.files) {
                Label("Share", systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            WideButton("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(archive.files) }
            if archive.isProtected { CopyPasswordButton(password: model.password) }
        }
    }
}
