import KorobkaCore
import KorobkaEngine
import SwiftUI

struct ArchiveView: View {
    @Environment(Session.self) private var session
    @Bindable var model: ArchiveModel

    var body: some View {
        VStack(spacing: 0) {
            ArchiveHeader(model: model)
                .padding(Theme.margin)
            switch model.state {
            case .loading:
                Spacer()
                ProgressView()
                Spacer()
            case .locked:
                locked
            case .failed(let error):
                failure(error)
            case .ready(let contents):
                notices(contents)
                files
                bottomBar(contents)
            }
        }
    }

    // MARK: Without contents

    private var locked: some View {
        VStack(alignment: .leading, spacing: 0) {
            Card {
                Text("Everything in this archive is encrypted, even the file names.")
                PasswordPrompt(isWrong: model.passwordWasWrong, password: $model.password) { reload() }
                HStack {
                    Spacer()
                    MainButton("Open") { reload() }
                        .disabled(model.password.isEmpty)
                }
            }
            .padding(.horizontal, Theme.margin)
            Spacer()
        }
    }

    private func reload() {
        Task { await model.load() }
    }

    private func failure(_ error: ArchiveError) -> some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 34))
                .foregroundStyle(Theme.caution)
                .accessibilityHidden(true)
            Text(verbatim: error.title)
                .font(.system(size: 18, weight: .semibold))
            Text(verbatim: error.advice)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
                .textSelection(.enabled)
            HStack {
                Button("Pack This File") { session.pack([model.url]) }
                Button("Back") { session.startOver() }
            }
            .controlSize(.large)
            .padding(.top, 10)
            Spacer()
            Spacer()
        }
        .padding(Theme.margin)
        .frame(maxWidth: .infinity)
    }

    // MARK: With contents

    @ViewBuilder private func notices(_ contents: ArchiveContents) -> some View {
        VStack(spacing: 12) {
            if model.asksForPassword {
                Card {
                    PasswordPrompt(isWrong: model.passwordWasWrong, password: $model.password) {
                        session.continueWithPassword()
                    }
                }
            }
            if let report = contents.windowsReport, !report.problems.isEmpty {
                WindowsProblems(report: report) { session.repair(model) }
            }
            if let codePage = contents.codePage,
                codePage != .utf8 || contents.windowsReport?.unmarkedNamesAreUTF8 == false
            {
                EncodingMenu(codePage: codePage) { page in Task { await model.load(codePage: page) } }
            }
        }
        .padding(.horizontal, Theme.margin)
        .padding(.bottom, 12)
    }

    private var files: some View {
        VStack(spacing: 0) {
            Divider()
            Group {
                if model.query.isEmpty {
                    List(model.tree, children: \.children, selection: $model.selection) {
                        FileRow(node: $0, showsPath: false)
                    }
                } else {
                    List(model.matches, selection: $model.selection) { FileRow(node: $0, showsPath: true) }
                        .overlay {
                            if model.matches.isEmpty { ContentUnavailableView.search(text: model.query) }
                        }
                }
            }
            .listStyle(.inset)
            .contextMenu(forSelectionType: String.self) { ids in
                if !ids.isEmpty {
                    Button("Unpack Selected") { unpack(ids, into: homeFolder) }
                    Button("Unpack Selected to…") { chooseFolder { unpack(ids, into: $0) } }
                }
            } primaryAction: { ids in
                openForPreview(ids)
            }
        }
    }

    private func bottomBar(_ contents: ArchiveContents) -> some View {
        BottomBar {
            TextField("Find a file", text: $model.query)
                .textFieldStyle(.roundedBorder)
                .controlSize(.large)
                .frame(maxWidth: 170)
        } trailing: {
            Button("Unpack to…") { chooseFolder { unpack(model.selection, into: $0) } }
                .controlSize(.large)
            // Return in the search field must not unpack anything.
            MainButton(model.selection.isEmpty ? "Unpack" : "Unpack Selected", isDefault: model.query.isEmpty) {
                unpackHere()
            }
            .disabled(contents.entries.isEmpty)
        }
    }

    // MARK: Actions

    private var homeFolder: URL { model.url.deletingLastPathComponent() }

    private func unpackHere() {
        // Archives opened from a read-only place, such as a disk image.
        if FileManager.default.isWritableFile(atPath: homeFolder.path) {
            unpack(model.selection, into: homeFolder)
        } else {
            chooseFolder { unpack(model.selection, into: $0) }
        }
    }

    private func unpack(_ selection: Set<String>, into folder: URL) {
        session.unpack(model, selection: selection, into: folder)
    }

    private func chooseFolder(_ use: @escaping @MainActor (URL) -> Void) {
        FilePanels.chooseFolder(startingAt: homeFolder, use)
    }

    private func openForPreview(_ ids: Set<String>) {
        guard ids.count == 1, let id = ids.first, let node = model.node(id) else { return }
        session.preview(node, in: model)
    }
}

// MARK: - Parts

private struct ArchiveHeader: View {
    @Environment(Session.self) private var session
    let model: ArchiveModel

    var body: some View {
        HStack(spacing: 12) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: model.url.path))
                .resizable()
                .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: model.url.lastPathComponent)
                    .font(.system(size: 18, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let contents = model.contents {
                    HStack(spacing: 6) {
                        FileSummary(count: contents.fileCount, size: contents.totalSize)
                        if contents.isEncrypted {
                            Label("Password protected", systemImage: "lock.fill")
                        }
                    }
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                }
            }
            Spacer(minLength: 0)
            Menu("More", systemImage: "ellipsis.circle") {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([model.url]) }
                Button("Make a Copy for Windows") { session.repair(model) }
                    .disabled(model.contents == nil)
                Button("Pack This File") { session.pack([model.url]) }
                Divider()
                Button("Close Archive") { session.startOver() }
            }
            .labelStyle(.iconOnly)
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
    }
}

/// The archive in hand is the kind that arrives on Windows as gibberish.
private struct WindowsProblems: View {
    let report: ZipReport
    let repair: () -> Void

    var body: some View {
        Card {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("This archive will cause trouble on Windows").fontWeight(.semibold)
                    ForEach(lines, id: \.self) { problem in
                        StatusLine(text(for: problem), tone: .caution)
                    }
                }
                Spacer(minLength: 12)
                Button("Fix", systemImage: "wand.and.stars", action: repair)
                    .controlSize(.large)
                    .help("Creates a clean copy next to this archive")
            }
        }
    }

    private var lines: [ZipReport.Problem] {
        ZipReport.Problem.allCases.filter { report.problems.contains($0) }
    }

    private func text(for problem: ZipReport.Problem) -> LocalizedStringKey {
        switch problem {
        case .unmarkedNames: "Non-Latin file names may turn into gibberish"
        case .decomposedNames: "Letters like “й” and “ё” will fall apart"
        case .macJunk: "There are macOS service files inside"
        case .forbiddenNames: "Some names are not allowed on Windows"
        }
    }
}

private struct EncodingMenu: View {
    let codePage: CodePage
    let choose: (CodePage) -> Void

    var body: some View {
        HStack {
            Text("Old archive. Encoding of the names:")
                .foregroundStyle(.secondary)
            Menu {
                ForEach(CodePage.allCases) { page in
                    Button(page.title) { choose(page) }
                }
            } label: {
                Text(codePage.title)
            }
            .fixedSize()
            Spacer(minLength: 0)
        }
        .font(.callout)
        .help("If the names look wrong, choose another encoding")
    }
}

private struct FileRow: View {
    let node: ArchiveNode
    let showsPath: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: FileIcons.icon(for: node))
                .resizable()
                .frame(width: 18, height: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: node.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if showsPath, let parent {
                    Text(verbatim: parent)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.head)
                }
            }
            Spacer(minLength: 8)
            if !node.isDirectory || node.size > 0 {
                Text(verbatim: node.size.fileSize)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
    }

    private var parent: String? {
        guard let slash = node.id.lastIndex(of: "/") else { return nil }
        return String(node.id[..<slash])
    }
}
