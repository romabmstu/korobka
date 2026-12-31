import Foundation
import KorobkaCore
import KorobkaEngine
import Observation

/// Files on their way into an archive.
@MainActor
@Observable
final class PackModel {
    private(set) var sources: [URL]
    /// Archive name without an extension.
    var name: String
    var folder: URL
    var options: PackingOptions {
        didSet { if options.audience != oldValue.audience { replan() } }
    }
    var usesPassword = false
    var password = ""
    /// RARLAB's own tool is installed; without it RAR archives only store files.
    let compressesRar: Bool

    /// `nil` while the files are being looked through.
    private(set) var plan: PackingPlan?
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

    /// What will really be used: the password counts only while its switch is on.
    var effectiveOptions: PackingOptions {
        var options = options
        options.password = usesPassword ? password : nil
        return options
    }

    /// Files go into the archive as they are, whatever the compression setting says.
    var storesOnly: Bool { options.format == .rar && !compressesRar }

    var isMacOnly: Bool {
        get { options.audience == .macOnly }
        set { options.audience = newValue ? .macOnly : .everyone }
    }

    var passwordCheck: PasswordCheck { PasswordCheck.check(password, for: options.format) }

    var canPack: Bool {
        guard let plan, plan.fileCount > 0 || !plan.items.isEmpty else { return false }
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        guard usesPassword, options.format.supportsPassword else { return true }
        return !password.isEmpty && passwordCheck.isUsable
    }

    func add(_ urls: [URL]) {
        sources = Self.unique(sources + urls)
        followSources()
    }

    func remove(_ url: URL) {
        sources.removeAll { $0 == url }
        followSources()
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
        plan = nil
        let sources = sources
        let audience = options.audience
        planning = Task { [weak self] in
            let work = Task.detached(priority: .userInitiated) {
                try PackingPlanner.plan(for: sources, audience: audience)
            }
            let result = await withTaskCancellationHandler {
                try? await work.value
            } onCancel: {
                work.cancel()
            }
            guard !Task.isCancelled else { return }
            self?.plan = result ?? PackingPlan()
        }
    }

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
