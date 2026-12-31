import Foundation
import KorobkaCore
import KorobkaEngine
import Observation

/// An archive that does not exist yet: chosen files and how to pack them.
@MainActor
@Observable
final class DraftModel {
    private(set) var sources: [URL]
    /// Archive name without an extension.
    var name: String
    var folder: URL
    var options: PackingOptions
    var usesPassword = false
    var password = ""
    var selection: Set<String> = []
    /// RARLAB's own tool is installed; without it RAR archives only store files.
    let compressesRar: Bool

    /// `nil` while the files are being looked through.
    private(set) var plan: PackingPlan?
    private(set) var files = FileTree()
    private var excluded: Set<String> = []
    private var planning: Task<Void, Never>?
    /// Stops following the files once the name was typed by hand.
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

    /// What will really be used: the password counts only while its switch is on.
    var effectiveOptions: PackingOptions {
        var options = options
        options.password = isEncrypted ? password : nil
        options.hidesNames = true
        options.audience = plan?.audience ?? .everyone
        return options
    }

    /// Off for formats without passwords, but remembered for the others.
    var isEncrypted: Bool {
        get { usesPassword && options.format.supportsPassword }
        set { usesPassword = newValue }
    }

    /// The last password made up here. Its owner has never typed it, so nobody
    /// remembers it.
    private(set) var generatedPassword: String?

    func generatePassword() {
        password = PasswordGenerator.make()
        generatedPassword = password
    }

    /// Files go into the archive as they are, whatever the compression setting says.
    var storesOnly: Bool { options.format == .rar && !compressesRar }

    var passwordCheck: PasswordCheck { PasswordCheck.check(password, for: options.format) }

    /// Folders alone: there is nothing a password could hide.
    var hasNothingToEncrypt: Bool { plan.map { $0.fileCount == 0 } ?? false }

    var canCreate: Bool {
        guard let plan, !plan.items.isEmpty, !trimmedName.isEmpty else { return false }
        guard isEncrypted else { return true }
        return !password.isEmpty && passwordCheck.isUsable && !hasNothingToEncrypt
    }

    var trimmedName: String { name.trimmingCharacters(in: .whitespaces) }

    /// Set when the chosen name is taken and the archive will get another one.
    var alternativeName: String? {
        let wanted = trimmedName
        guard !wanted.isEmpty else { return nil }
        let name = Packer.freeName(for: wanted, format: options.format, in: folder)
        return name == wanted ? nil : name + "." + options.format.fileExtension
    }

    // MARK: Files

    func add(_ urls: [URL]) {
        // Adding a file back also undoes its removal.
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

    /// The file on disk behind a row.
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
        // The old list stays on screen until the new one is ready.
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

    /// Next to the files, or Downloads when that place is read-only.
    private static func suggestedFolder(for sources: [URL]) -> URL {
        let downloads = URL.downloadsDirectory
        guard let parent = sources.first?.deletingLastPathComponent() else { return downloads }
        return FileManager.default.isWritableFile(atPath: parent.path) ? parent : downloads
    }
}
