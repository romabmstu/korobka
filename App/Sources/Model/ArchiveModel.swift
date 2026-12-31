import Foundation
import KorobkaCore
import KorobkaEngine
import Observation

/// An archive on disk: opened by the user or just created here.
@MainActor
@Observable
final class ArchiveModel {
    enum State {
        case loading
        /// The list of files itself is encrypted.
        case locked
        case ready(ArchiveContents)
        case failed(ArchiveError)
    }

    let url: URL
    let fileSize: Int64
    /// Set for an archive that was created in this window.
    let created: PackedArchive?
    private(set) var state: State
    private(set) var files = FileTree()
    /// What the list shows: everything or only the matches.
    private(set) var visibleFiles = FileTree()
    var selection: Set<String> = []
    var query = "" {
        didSet { if query != oldValue { filter() } }
    }

    var password = ""
    /// The password opened something, so there is no reason to ask again.
    private(set) var isPasswordAccepted = false
    private(set) var passwordWasWrong = false
    /// A generated password nobody has copied yet. Closing the window would lose
    /// it, and the archive with it.
    private(set) var isPasswordAtRisk = false
    /// Grows every time the password field should take the keyboard.
    private(set) var passwordRequests = 0

    /// Where to unpack.
    var folder: URL
    var unpacked: ExtractionResult?

    private let toolbox: Toolbox
    private var loading: Task<Void, Never>?

    init(url: URL, toolbox: Toolbox) {
        let first = ArchiveNaming.firstVolume(of: url)
        self.url = first
        self.toolbox = toolbox
        created = nil
        state = .loading
        fileSize = Int64((try? first.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        folder = Self.suggestedFolder(for: first)
    }

    /// An archive that has just been created and read back.
    init(
        created archive: PackedArchive, contents: ArchiveContents, password: String?, isGenerated: Bool,
        toolbox: Toolbox
    ) {
        let tree = FileTree(contents)
        url = archive.files[0]
        self.toolbox = toolbox
        created = archive
        state = .ready(contents)
        files = tree
        visibleFiles = tree
        fileSize = archive.size
        folder = archive.files[0].deletingLastPathComponent()
        self.password = password ?? ""
        isPasswordAccepted = password != nil
        isPasswordAtRisk = password != nil && isGenerated
    }

    var contents: ArchiveContents? {
        if case .ready(let contents) = state { contents } else { nil }
    }

    /// Contents are encrypted and nothing has opened them yet.
    var needsPassword: Bool { contents?.isEncrypted == true && !isPasswordAccepted }

    var usablePassword: String? { password.isEmpty ? nil : password }

    /// Reads the list of files. Returns once the state has settled.
    func load(codePage: CodePage? = nil) async {
        loading?.cancel()
        let task = Task { await read(codePage: codePage) }
        loading = task
        await task.value
    }

    func copyPassword() {
        Clipboard.copySecret(password)
        isPasswordAtRisk = false
    }

    /// The user knows and does not mind; quitting must not ask again.
    func giveUpPassword() {
        isPasswordAtRisk = false
    }

    func askForPassword() {
        passwordRequests += 1
    }

    func rejectPassword() {
        passwordWasWrong = !password.isEmpty
        isPasswordAccepted = false
        password = ""
        askForPassword()
    }

    func acceptPassword() {
        guard usablePassword != nil else { return }
        passwordWasWrong = false
        isPasswordAccepted = true
    }

    private func read(codePage: CodePage?) async {
        do {
            let contents = try await ArchiveReader(toolbox: toolbox).read(
                url, password: usablePassword, codePage: codePage, fallback: Preferences.fallbackCodePage)
            let files = await Task.detached(priority: .userInitiated) { FileTree(contents) }.value
            guard !Task.isCancelled else { return }
            // The list opened only because the password was right.
            if case .locked = state { acceptPassword() }
            self.files = files
            selection = []
            passwordWasWrong = false
            state = .ready(contents)
            filter()
        } catch is CancellationError {
            return
        } catch ArchiveError.passwordRequired {
            state = .locked
        } catch ArchiveError.wrongPassword {
            rejectPassword()
            state = .locked
        } catch let error as ArchiveError {
            state = .failed(error)
        } catch {
            state = .failed(.failed(error.localizedDescription))
        }
    }

    private func filter() {
        let query = query.trimmingCharacters(in: .whitespaces)
        selection = []
        visibleFiles = query.isEmpty ? files : files.matching(query)
    }

    /// Next to the archive, or Downloads when that place is read-only, such as
    /// a disk image.
    private static func suggestedFolder(for archive: URL) -> URL {
        let parent = archive.deletingLastPathComponent()
        return FileManager.default.isWritableFile(atPath: parent.path) ? parent : .downloadsDirectory
    }
}
