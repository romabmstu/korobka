import Foundation
import KorobkaCore
import KorobkaEngine
import Observation

@MainActor
@Observable
final class ArchiveModel {
    enum State {
        case loading
        /// File names are encrypted as well.
        case locked
        case ready(ArchiveContents)
        case failed(ArchiveError)
    }

    let url: URL
    let fileSize: Int64
    let created: PackedArchive?
    private(set) var state: State
    private(set) var files = FileTree()
    /// `files` filtered by `query`.
    private(set) var visibleFiles = FileTree()
    var selection: Set<String> = []
    var query = "" {
        didSet { if query != oldValue { filter() } }
    }

    var password = ""
    private(set) var isPasswordAccepted = false
    private(set) var passwordWasWrong = false
    /// Generated here and not copied yet.
    private(set) var isPasswordAtRisk = false
    /// Incremented to move the focus to the password field.
    private(set) var passwordRequests = 0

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

    var needsPassword: Bool { contents?.isEncrypted == true && !isPasswordAccepted }

    var usablePassword: String? { password.isEmpty ? nil : password }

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
            // File names were encrypted, so the password must be right.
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

    /// Downloads if the archive is on a read-only volume.
    private static func suggestedFolder(for archive: URL) -> URL {
        let parent = archive.deletingLastPathComponent()
        return FileManager.default.isWritableFile(atPath: parent.path) ? parent : .downloadsDirectory
    }
}
