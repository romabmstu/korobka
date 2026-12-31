import KorobkaCore
import KorobkaEngine
import QuickLook
import SwiftUI

/// The main part of a window: the files, or an invitation to bring some.
struct ContentView: View {
    @Environment(Session.self) private var session

    var body: some View {
        @Bindable var session = session
        screen
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .acceptsFiles()
            .quickLookPreview($session.preview)
            .alert(
                session.problem?.title ?? "", isPresented: $session.isShowingProblem, presenting: session.problem
            ) { _ in
                Button("OK") {}
            } message: { problem in
                Text(verbatim: problem.advice)
            }
    }

    @ViewBuilder private var screen: some View {
        switch session.screen {
        case .start: StartView()
        case .draft(let draft): DraftFiles(draft: draft)
        case .archive(let model):
            switch model.state {
            case .loading: ProgressView()
            case .locked: LockedView(model: model)
            case .ready: ArchiveFiles(model: model)
            case .failed(let error): FailedView(error: error)
            }
        }
    }
}

private struct StartView: View {
    @Environment(Session.self) private var session

    var body: some View {
        Message(
            symbol: "archivebox", title: "Drop files or an archive here",
            text: Text("Files become an archive, an archive opens")
        ) {
            Button("Choose…") { FilePanels.chooseAnything { session.open($0) } }
                .controlSize(.large)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottom) { FinderMenuOffer().padding(20) }
    }
}

/// Shown until the items in the Finder's context menu are switched on.
private struct FinderMenuOffer: View {
    @State private var menu = FinderMenuStatus()

    var body: some View {
        Group {
            if !menu.isEnabled {
                Button("Add Korobka to the Right-Click Menu…") { menu.showSwitch() }
                    .buttonStyle(.link)
                    .help("Opens System Settings. Turn on Korobka there.")
            }
        }
        .followsActivation { menu.refresh() }
    }
}

private struct DraftFiles: View {
    @Environment(Session.self) private var session
    @Bindable var draft: DraftModel

    var body: some View {
        if draft.files.isEmpty {
            if draft.plan == nil {
                ProgressView()
            } else {
                Message(symbol: "doc", title: "There is nothing inside", text: Text("No files were found."))
            }
        } else {
            FileList(
                files: draft.files, selection: $draft.selection,
                actions: FileListActions(
                    open: { session.look(at: $0, .defaultApp) },
                    quickLook: { session.look(at: $0, .quickLook) },
                    remove: { session.remove($0, from: draft) })
            )
            .disabled(session.work != nil)
        }
    }
}

private struct ArchiveFiles: View {
    @Environment(Session.self) private var session
    @Bindable var model: ArchiveModel

    var body: some View {
        FileList(
            files: model.visibleFiles, selection: $model.selection, showsParents: !model.query.isEmpty,
            actions: FileListActions(
                open: { session.look(at: $0, .defaultApp) },
                quickLook: { session.look(at: $0, .quickLook) },
                unpack: { session.unpack(model, selection: $0) },
                drag: { session.dragSource(for: $0) })
        )
        .overlay {
            if model.visibleFiles.isEmpty {
                if model.query.isEmpty {
                    Message(symbol: "archivebox", title: "The archive is empty")
                } else {
                    ContentUnavailableView.search(text: model.query)
                }
            }
        }
        .disabled(session.work != nil)
    }
}

/// Even the names of the files are encrypted.
private struct LockedView: View {
    @Bindable var model: ArchiveModel

    var body: some View {
        Message(
            symbol: "lock", title: "The archive is protected with a password",
            text: Text("The names of the files are hidden too.")
        ) {
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    PasswordPrompt(model: model, submit: open)
                        .frame(width: 220)
                    Button("Open", action: open)
                        .keyboardShortcut(.defaultAction)
                        .disabled(model.password.isEmpty)
                }
                .controlSize(.large)
                // Takes up space at all times, so nothing jumps.
                Note("Wrong password. Check the keyboard layout and Caps Lock.", tone: .problem)
                    .opacity(model.passwordWasWrong ? 1 : 0)
                    .accessibilityHidden(!model.passwordWasWrong)
            }
        }
    }

    private func open() {
        Task { await model.load() }
    }
}

private struct FailedView: View {
    @Environment(Session.self) private var session
    let error: ArchiveError

    var body: some View {
        Message(symbol: "exclamationmark.triangle", title: "\(error.title)", text: Text(verbatim: error.advice)) {
            Button("Choose Another File…") { FilePanels.chooseAnything { session.open($0) } }
                .controlSize(.large)
        }
    }
}

/// A few words in the middle of an empty window.
private struct Message<Actions: View>: View {
    let symbol: String
    let title: LocalizedStringKey
    var text: Text?
    @ViewBuilder var actions: Actions

    init(
        symbol: String, title: LocalizedStringKey, text: Text? = nil,
        @ViewBuilder actions: () -> Actions = { EmptyView() }
    ) {
        self.symbol = symbol
        self.title = title
        self.text = text
        self.actions = actions()
    }

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(.tertiary)
                .padding(.bottom, 10)
                .accessibilityHidden(true)
            Text(title)
                .font(.title2.weight(.semibold))
            text?
                .foregroundStyle(.secondary)
                .frame(maxWidth: 360)
            actions
                .padding(.top, 14)
        }
        .multilineTextAlignment(.center)
        .padding(24)
        // A little above the middle looks like the middle.
        .padding(.bottom, 40)
    }
}
