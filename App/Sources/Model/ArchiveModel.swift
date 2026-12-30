import Foundation
import KorobkaCore
import KorobkaEngine
import Observation

/// An opened archive.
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
    private(set) var state = State.loading
    private(set) var tree: [ArchiveNode] = []
    var selection: Set<String> = []
    var query = "" {
        didSet { updateMatches() }
    }
    private(set) var matches: [ArchiveNode] = []

    var password = ""
    /// The files are encrypted and there is no working password yet.
    var asksForPassword = false
    private(set) var passwordWasWrong = false

    private var allNodes: [ArchiveNode] = []
    private let toolbox: Toolbox
    private var loading: Task<Void, Never>?

    init(url: URL, toolbox: Toolbox) {
        let first = ArchiveNaming.firstVolume(of: url)
        self.url = first
        self.toolbox = toolbox
        fileSize = (try? first.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
    }

    var contents: ArchiveContents? {
        if case .ready(let contents) = state { contents } else { nil }
    }

    var usablePassword: String? { password.isEmpty ? nil : password }

    /// Reads the list of files. Returns once the state has settled.
    func load(codePage: CodePage? = nil) async {
        loading?.cancel()
        let task = Task { await read(codePage: codePage) }
        loading = task
        await task.value
    }

    func node(_ id: String) -> ArchiveNode? {
        allNodes.first { $0.id == id }
    }

    func rejectPassword() {
        passwordWasWrong = !password.isEmpty
        password = ""
        asksForPassword = true
    }

    func acceptPassword() {
        passwordWasWrong = false
        asksForPassword = false
    }

    private func read(codePage: CodePage?) async {
        if contents == nil { state = .loading }
        do {
            let contents = try await ArchiveReader(toolbox: toolbox).read(
                url, password: usablePassword, codePage: codePage, fallback: Preferences.fallbackCodePage)
            let (tree, nodes) = await Task.detached(priority: .userInitiated) {
                let tree = ArchiveNode.tree(from: contents.entries)
                return (tree, Self.flatten(tree))
            }.value
            guard !Task.isCancelled else { return }
            self.tree = tree
            allNodes = nodes
            selection = []
            passwordWasWrong = false
            updateMatches()
            state = .ready(contents)
        } catch is CancellationError {
            return
        } catch ArchiveError.passwordRequired {
            state = .locked
        } catch ArchiveError.wrongPassword {
            passwordWasWrong = !password.isEmpty
            password = ""
            state = .locked
        } catch let error as ArchiveError {
            state = .failed(error)
        } catch {
            state = .failed(.failed(error.localizedDescription))
        }
    }

    private func updateMatches() {
        let query = query.trimmingCharacters(in: .whitespaces)
        // A flat list of a huge archive is no easier to read than the archive.
        matches =
            query.isEmpty
            ? [] : Array(allNodes.lazy.filter { $0.name.localizedStandardContains(query) }.prefix(1000))
    }

    private nonisolated static func flatten(_ nodes: [ArchiveNode]) -> [ArchiveNode] {
        nodes.flatMap { node in
            let leaf = ArchiveNode(leafOf: node)
            return [leaf] + flatten(node.children ?? [])
        }
    }
}
