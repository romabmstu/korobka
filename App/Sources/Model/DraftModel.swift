import Foundation
import KorobkaCore
import KorobkaEngine
import Observation

@MainActor
@Observable
final class DraftModel {
    private(set) var sources: [URL]
    /// Without an extension.
    var name: String
    var folder: URL
    var options: PackingOptions
    var usesPassword = false
    var password = ""
    var selection: Set<String> = []
    /// RARLAB's `rar` is installed.
    let compressesRar: Bool

    /// `nil` while the disk is being read.
    private(set) var plan: PackingPlan?
    private(set) var files = FileTree()
    private var excluded: Set<String> = []
    private var planning: Task<Void, Never>?
    /// Differs from `name` once the user has edited it.
    @ObservationIgnored private var suggestedName: String

    init(sources: [URL], options: PackingOptions, compressesRar: Bool = false) {
        self.sources = Self.unique(sources)
        self.options = options
        self.compressesRar = compressesRar
        let suggestion = Self.suggestedName(for: sources)
        name = suggestion
        suggestedName = suggestion
        folder = Self.suggestedFolder(for: sources)
        replan()
    }

    // MARK: Options

    var effectiveOptions: PackingOptions {
        var options = options
        options.password = isEncrypted ? password : nil
        options.hidesNames = true
        options.audience = plan?.audience ?? .everyone
        return options
    }

    var isEncrypted: Bool {
        get { usesPassword && options.format.supportsPassword }
        set { usesPassword = newValue }
    }

    private(set) var generatedPassword: String?

    func generatePassword() {
        password = PasswordGenerator.make()
        generatedPassword = password
    }

    var storesOnly: Bool { options.format == .rar && !compressesRar }

    var passwordCheck: PasswordCheck { PasswordCheck.check(password, for: options.format) }

    var hasNothingToEncrypt: Bool { plan.map { $0.fileCount == 0 } ?? false }

    var canCreate: Bool {
        guard let plan, !plan.items.isEmpty, !trimmedName.isEmpty else { return false }
        guard isEncrypted else { return true }
        return !password.isEmpty && passwordCheck.isUsable && !hasNothingToEncrypt
    }

    var trimmedName: String { name.trimmingCharacters(in: .whitespaces) }

    /// The file name to be used if the chosen one is taken.
    var alternativeName: String? {
        let wanted = trimmedName
        guard !wanted.isEmpty else { return nil }
        let name = Packer.freeName(for: wanted, format: options.format, in: folder)
        return name == wanted ? nil : name + "." + options.format.fileExtension
    }

    // MARK: Files

    func add(_ urls: [URL]) {
        let added = Set(urls.map(\.path))
        excluded = excluded.filter { path in !added.contains(path) }
        sources = Self.unique(sources + urls)
        followSources()
    }

    func remove(_ paths: Set<String>) {
        guard let plan else { return }
        var top: Set<String> = []
        for item in plan.items where paths.contains(item.path) {
            if item.path.contains("/") { excluded.insert(item.source) } else { top.insert(item.source) }
        }
        sources.removeAll { top.contains($0.path) || top.contains($0.standardizedFileURL.path) }
        selection = []
        followSources()
    }

    func source(of path: String) -> URL? {
        plan?.items.first { $0.path == path }.map { URL(fileURLWithPath: $0.source) }
    }

    private func followSources() {
        if name == suggestedName {
            suggestedName = Self.suggestedName(for: sources)
            name = suggestedName
        }
        replan()
    }

    private func replan() {
        planning?.cancel()
        // `files` keeps the old list until the new one is ready.
        plan = nil
        let sources = sources
        let excluded = excluded
        planning = Task { [weak self] in
            let work = Task.detached(priority: .userInitiated) {
                let plan = try PackingPlanner.plan(for: sources, excluding: excluded)
                return (plan, FileTree(plan))
            }
            let result = await withTaskCancellationHandler {
                try? await work.value
            } onCancel: {
                work.cancel()
            }
            guard !Task.isCancelled, let self else { return }
            self.plan = result?.0 ?? PackingPlan()
            files = result?.1 ?? FileTree()
        }
    }

    // MARK: Suggestions

    private static func unique(_ urls: [URL]) -> [URL] {
        var seen: Set<String> = []
        return urls.filter { seen.insert($0.standardizedFileURL.path).inserted }
    }

    private static func suggestedName(for sources: [URL]) -> String {
        guard sources.count == 1, let only = sources.first else { return String(localized: "Archive") }
        let isFolder = (try? only.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
        let isPackage = (try? only.resourceValues(forKeys: [.isPackageKey]).isPackage) ?? false
        return isFolder && !isPackage ? only.lastPathComponent : only.deletingPathExtension().lastPathComponent
    }

    /// Downloads if the source is on a read-only volume.
    private static func suggestedFolder(for sources: [URL]) -> URL {
        let downloads = URL.downloadsDirectory
        guard let parent = sources.first?.deletingLastPathComponent() else { return downloads }
        return FileManager.default.isWritableFile(atPath: parent.path) ? parent : downloads
    }
}
