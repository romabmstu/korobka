import AppKit
import KorobkaCore
import KorobkaEngine
import Observation

/// State of one window: files on their way into an archive, or an archive.
@MainActor
@Observable
final class Session {
    enum Screen {
        case start
        case draft(DraftModel)
        case archive(ArchiveModel)
    }

    private(set) var screen = Screen.start
    private(set) var work: Work?
    var problem: ArchiveError?
    /// A file for Quick Look.
    var preview: URL?

    /// For the alert, which dismisses itself by writing `false`.
    var isShowingProblem: Bool {
        get { problem != nil }
        set { if !newValue { problem = nil } }
    }

    let toolbox: Toolbox
    /// Opens archives this window has no room for.
    @ObservationIgnored var openElsewhere: ([URL]) -> Void = { _ in }
    /// The window was only needed to unpack one archive.
    @ObservationIgnored var closeWindow: () -> Void = {}

    private let preferences = Preferences.shared
    private var running: Task<Void, Never>?
    /// The draft behind the archive on screen: "back" returns to it.
    private var previousDraft: DraftModel?
    /// What to do again once the password is typed.
    @ObservationIgnored private var pending: (() -> Void)?
    /// Files unpacked just to look at them; removed with the window.
    @ObservationIgnored private var temporary: [URL] = []

    init(toolbox: Toolbox) {
        self.toolbox = toolbox
    }

    /// Whether new files can take over this window.
    var isIdle: Bool {
        guard work == nil else { return false }
        return if case .start = screen { true } else { false }
    }

    // MARK: Coming in

    /// Archives get opened, everything else gets packed.
    func open(_ urls: [URL], unpackingAtOnce: Bool = false) {
        let urls = urls.filter(\.isFileURL)
        guard work == nil, !urls.isEmpty else { return }
        if case .draft(let draft) = screen {
            draft.add(urls)
        } else if urls.allSatisfy({ ArchiveNaming.isArchive($0) }) {
            openArchive(urls[0], unpackingAtOnce: unpackingAtOnce)
            // Parts of the same archive are already here.
            let first = ArchiveNaming.firstVolume(of: urls[0])
            let others = urls.dropFirst().filter { ArchiveNaming.firstVolume(of: $0) != first }
            if !others.isEmpty { openElsewhere(others) }
        } else {
            startDraft(urls)
        }
    }

    func startDraft(_ urls: [URL]) {
        guard work == nil, !urls.isEmpty else { return }
        previousDraft = nil
        screen = .draft(DraftModel(sources: urls, options: preferences.packing, compressesRar: toolbox.rar != nil))
    }

    /// "Compress to ZIP" from the Finder: no questions asked, and the result
    /// appears where the files are.
    func zipAtOnce(_ urls: [URL]) {
        guard work == nil, !urls.isEmpty else { return }
        let draft = DraftModel(sources: urls, options: PackingOptions())
        screen = .draft(draft)
        create(draft, options: PackingOptions(), plan: nil, closingWindow: true)
    }

    private func openArchive(_ url: URL, unpackingAtOnce: Bool) {
        let model = ArchiveModel(url: url, toolbox: toolbox)
        previousDraft = nil
        pending = nil
        screen = .archive(model)
        Task {
            await model.load()
            guard unpackingAtOnce, model.contents != nil else { return }
            unpack(model, closingWindow: true)
        }
    }

    // MARK: Going back

    func goBack() {
        guard work == nil else { return }
        pending = nil
        if case .archive = screen, let draft = previousDraft {
            previousDraft = nil
            screen = .draft(draft)
        } else {
            previousDraft = nil
            screen = .start
        }
    }

    // MARK: Creating

    func remove(_ paths: Set<String>, from draft: DraftModel) {
        guard work == nil, !paths.isEmpty else { return }
        draft.remove(paths)
        if draft.sources.isEmpty { goBack() }
    }

    func create(_ draft: DraftModel) {
        guard draft.canCreate, let plan = draft.plan else { return }
        var remembered = draft.options
        remembered.volumeSize = nil
        preferences.packing = remembered
        create(draft, options: draft.effectiveOptions, plan: plan)
    }

    private func create(
        _ draft: DraftModel, options: PackingOptions, plan ready: PackingPlan?, closingWindow: Bool = false
    ) {
        let sources = draft.sources
        let name = draft.trimmedName
        let folder = draft.folder
        let toolbox = toolbox
        run(.creating) { report in
            let plan = try ready ?? PackingPlanner.plan(for: sources)
            var options = options
            options.audience = plan.audience
            let archive = try await Packer(toolbox: toolbox).pack(
                plan, sources: sources, name: name, into: folder, options: options, progress: report)
            return try await Self.readBack(archive, password: options.effectivePassword, toolbox: toolbox)
        } then: { [weak self] in
            if closingWindow {
                NSWorkspace.shared.activateFileViewerSelecting($0.archive.files)
                self?.closeWindow()
                return
            }
            let isGenerated = options.effectivePassword.map { $0 == draft.generatedPassword } ?? false
            self?.show($0, isPasswordGenerated: isGenerated)
            self?.previousDraft = draft
        }
    }

    /// The window shows what is really in the finished file, not what was
    /// supposed to get there.
    private nonisolated static func readBack(
        _ archive: PackedArchive, password: String?, toolbox: Toolbox
    ) async throws -> Finished {
        let contents = try await ArchiveReader(toolbox: toolbox).read(archive.files[0], password: password)
        return Finished(archive: archive, contents: contents, password: password)
    }

    private struct Finished: Sendable {
        let archive: PackedArchive
        let contents: ArchiveContents
        let password: String?
    }

    private func show(_ finished: Finished, isPasswordGenerated: Bool = false) {
        screen = .archive(
            ArchiveModel(
                created: finished.archive, contents: finished.contents, password: finished.password,
                isGenerated: isPasswordGenerated, toolbox: toolbox))
    }

    // MARK: Unpacking

    func unpack(_ model: ArchiveModel, selection: Set<String> = [], closingWindow: Bool = false) {
        guard let contents = model.contents else { return }
        pending = { [weak self] in self?.unpack(model, selection: selection, closingWindow: closingWindow) }
        guard hasPassword(for: model) else { return }
        let toolbox = toolbox
        let url = model.url
        let password = model.usablePassword
        let folder = model.folder
        let trash = preferences.trashesUnpacked && selection.isEmpty && model.created == nil
        model.unpacked = nil
        run(.unpacking, archive: model) { report in
            let result = try await Extractor(toolbox: toolbox).extract(
                url, contents: contents, password: password, selection: selection.sorted(), into: folder,
                progress: report)
            // Only a complete, undamaged copy justifies throwing the archive away.
            if trash, result.damaged.isEmpty { try? FileManager.default.trashItem(at: url, resultingItemURL: nil) }
            return result
        } then: { [weak self] result in
            model.unpacked = result
            guard let self else { return }
            if closingWindow || preferences.revealsResult {
                NSWorkspace.shared.activateFileViewerSelecting(result.items)
            }
            if closingWindow, result.damaged.isEmpty {
                closeWindow()
            } else if trash, !FileManager.default.fileExists(atPath: url.path) {
                goBack()  // The archive on screen is in the Trash now.
            }
        }
    }

    /// Makes a clean copy of an archive whose names would break on Windows.
    func makeReadableCopy(_ model: ArchiveModel) {
        guard let contents = model.contents else { return }
        pending = { [weak self] in self?.makeReadableCopy(model) }
        guard hasPassword(for: model) else { return }
        let toolbox = toolbox
        let url = model.url
        let password = model.usablePassword
        let name = ArchiveNaming.baseName(of: url) + " (Windows)"
        let folder = model.folder
        var options = PackingOptions(password: password)
        // Keep the kind of protection the recipient was expecting.
        if contents.windowsReport?.encryption == .zipCrypto { options.zipProtection = .zipCrypto }
        // ZIP cannot carry a password with Cyrillic letters.
        if let password, !PasswordCheck.check(password, for: .zip).isUsable { options.format = .sevenZip }
        let final = options
        run(.converting, archive: model) { report in
            let archive = try await Extractor(toolbox: toolbox).repack(
                url, contents: contents, password: password, name: name, into: folder, options: final, progress: report)
            return try await Self.readBack(archive, password: final.effectivePassword, toolbox: toolbox)
        } then: { [weak self] in
            self?.show($0)
        }
    }

    // MARK: Looking at single files

    enum Look { case quickLook, defaultApp }

    /// Shows one file without unpacking the rest.
    func look(at node: ArchiveNode, _ look: Look) {
        guard work == nil, !node.isDirectory else { return }
        switch screen {
        case .start: break
        case .draft(let draft): if let file = draft.source(of: node.id) { show(file, look) }
        case .archive(let model): show(node, in: model, look)
        }
    }

    private func show(_ file: URL, _ look: Look) {
        switch look {
        case .quickLook: preview = file
        case .defaultApp: NSWorkspace.shared.open(file)
        }
    }

    private func show(_ node: ArchiveNode, in model: ArchiveModel, _ look: Look) {
        guard let contents = model.contents else { return }
        pending = { [weak self] in self?.show(node, in: model, look) }
        guard hasPassword(for: model), let folder = temporaryFolder() else { return }
        let toolbox = toolbox
        let url = model.url
        let password = model.usablePassword
        run(.opening, archive: model) { report in
            try await Extractor(toolbox: toolbox).extract(
                url, contents: contents, password: password, selection: [node.id], into: folder, progress: report)
        } then: { [weak self] result in
            result.items.forEach { self?.show($0, look) }
        }
    }

    /// What dragging a file out to the Finder needs, or `nil` when the file
    /// cannot be unpacked yet.
    func dragSource(for node: ArchiveNode) -> DragSource? {
        guard work == nil, case .archive(let model) = screen, let contents = model.contents, !model.needsPassword
        else { return nil }
        return DragSource(
            toolbox: toolbox, archive: model.url, contents: contents, password: model.usablePassword, node: node)
    }

    private func temporaryFolder() -> URL? {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("korobka-preview-\(UUID().uuidString)", isDirectory: true)
        guard (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil else {
            return nil
        }
        temporary.append(folder)
        return folder
    }

    // MARK: Password

    /// The password has been typed: carry on with what needed it, or unpack.
    func continueWithPassword(for model: ArchiveModel) {
        guard model.usablePassword != nil else { return }
        if let pending { pending() } else { unpack(model) }
    }

    private func hasPassword(for model: ArchiveModel) -> Bool {
        guard model.needsPassword, model.usablePassword == nil else { return true }
        model.askForPassword()
        return false
    }

    // MARK: Running

    func cancel() {
        running?.cancel()
    }

    func close() {
        cancel()
        temporary.forEach { try? FileManager.default.removeItem(at: $0) }
        temporary = []
    }

    /// Shows progress while `operation` runs and passes its result on.
    private func run<Result: Sendable>(
        _ kind: Work.Kind, archive: ArchiveModel? = nil,
        _ operation: @escaping @Sendable (@escaping WorkProgress) async throws -> Result,
        then finish: @escaping @MainActor (Result) -> Void
    ) {
        guard self.work == nil else { return }
        let work = Work(kind)
        self.work = work
        let relay = ProgressRelay(work)
        running = Task {
            do {
                let result = try await operation { relay.report($0, $1) }
                self.work = nil
                pending = nil
                archive?.acceptPassword()
                finish(result)
                // Long jobs end while the user is elsewhere.
                if !NSApp.isActive, !NSApp.windows.allSatisfy({ !$0.isVisible }) {
                    NSApp.requestUserAttention(.informationalRequest)
                }
            } catch is CancellationError {
                // Back to where it started; nothing was left on disk.
            } catch let error as ArchiveError {
                if let archive, error == .wrongPassword || error == .passwordRequired {
                    archive.rejectPassword()
                } else {
                    problem = error
                }
            } catch {
                problem = .failed(error.localizedDescription)
            }
            // `finish` may have started something else.
            guard self.work === work || self.work == nil else { return }
            self.work = nil
            running = nil
        }
    }
}

/// Everything needed to unpack one row somewhere else, away from the main actor.
struct DragSource: Sendable {
    let toolbox: Toolbox
    let archive: URL
    let contents: ArchiveContents
    let password: String?
    let node: ArchiveNode

    func write(to target: URL) async throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("korobka-drag-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let result = try await Extractor(toolbox: toolbox).extract(
            archive, contents: contents, password: password, selection: [node.id], into: folder)
        guard let item = result.items.first else { throw ArchiveError.nothingToPack }
        try FileManager.default.moveItem(at: item, to: target)
    }
}
