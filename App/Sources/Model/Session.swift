import AppKit
import KorobkaCore
import KorobkaEngine
import Observation

/// Work in progress, as shown on screen.
@MainActor
@Observable
final class Work {
    enum Kind { case packing, unpacking, repairing, previewing }

    let kind: Kind
    private(set) var phase = WorkPhase.preparing
    private(set) var fraction: Double?
    private(set) var currentFile: String?

    init(_ kind: Kind) {
        self.kind = kind
    }

    fileprivate func update(_ phase: WorkPhase, _ progress: EngineProgress) {
        self.phase = phase
        fraction = progress.fraction
        if let file = progress.currentFile { currentFile = file }
    }
}

enum Outcome {
    case packed(PackedArchive, password: String?, format: ArchiveFormat, forWindows: Bool)
    case unpacked(ExtractionResult, from: URL)
}

/// State of one window: from a drop to a finished archive.
@MainActor
@Observable
final class Session {
    enum Screen {
        case start
        case pack(PackModel)
        case archive(ArchiveModel)
        case done(Outcome)
    }

    private(set) var screen = Screen.start
    private(set) var work: Work?
    var problem: ArchiveError?

    /// For the alert, which dismisses itself by writing `false`.
    var isShowingProblem: Bool {
        get { problem != nil }
        set { if !newValue { problem = nil } }
    }

    let toolbox: Toolbox
    private let preferences = Preferences.shared
    private var running: Task<Void, Never>?
    /// What to do again once the password is typed.
    @ObservationIgnored private var pending: (() -> Void)?
    /// Files unpacked just to look at them; removed with the window.
    @ObservationIgnored private var previews: [URL] = []

    init(toolbox: Toolbox) {
        self.toolbox = toolbox
    }

    /// Whether new files can take over this window.
    var isIdle: Bool {
        guard work == nil else { return false }
        return switch screen {
        case .start, .done: true
        case .pack, .archive: false
        }
    }

    // MARK: Coming in

    /// Archives get opened, everything else gets packed.
    func open(_ urls: [URL], unpackingAtOnce: Bool = false) {
        let urls = urls.filter(\.isFileURL)
        guard work == nil, !urls.isEmpty else { return }
        if case .pack(let model) = screen {
            model.add(urls)
        } else if urls.count == 1, ArchiveNaming.isArchive(urls[0]) {
            openArchive(urls[0], unpackingAtOnce: unpackingAtOnce)
        } else {
            pack(urls)
        }
    }

    func pack(_ urls: [URL]) {
        var options = preferences.packing
        if options.format == .rar, toolbox.rar == nil { options.format = .zip }
        screen = .pack(PackModel(sources: urls, options: options))
    }

    /// "Zip for Windows" from the Finder: no questions asked.
    func packAtOnce(_ urls: [URL]) {
        guard work == nil, !urls.isEmpty else { return }
        let model = PackModel(sources: urls, options: PackingOptions())
        start(model, plan: nil, options: PackingOptions())
    }

    func startOver() {
        guard work == nil else { return }
        pending = nil
        screen = .start
    }

    private func openArchive(_ url: URL, unpackingAtOnce: Bool) {
        let model = ArchiveModel(url: url, toolbox: toolbox)
        screen = .archive(model)
        Task {
            await model.load()
            if unpackingAtOnce, model.contents != nil { unpack(model, into: model.url.deletingLastPathComponent()) }
        }
    }

    // MARK: Packing

    func pack(_ model: PackModel) {
        guard model.canPack, let plan = model.plan else { return }
        var remembered = model.options
        remembered.password = nil
        remembered.volumeSize = nil
        remembered.audience = .everyone
        preferences.packing = remembered
        start(model, plan: plan, options: model.effectiveOptions)
    }

    private func start(_ model: PackModel, plan ready: PackingPlan?, options: PackingOptions) {
        let sources = model.sources
        let name = model.name.trimmingCharacters(in: .whitespaces)
        let folder = model.folder
        let toolbox = toolbox
        let test = preferences.testsArchives
        run(.packing) { report in
            let plan = try ready ?? PackingPlanner.plan(for: sources, audience: options.audience)
            let archive = try await Packer(toolbox: toolbox).pack(
                plan, sources: sources, name: name, into: folder, options: options, test: test, progress: report)
            return .packed(
                archive, password: options.effectivePassword, format: options.format,
                forWindows: options.audience == .everyone)
        }
    }

    // MARK: Unpacking

    func unpack(_ model: ArchiveModel, selection: Set<String> = [], into folder: URL) {
        guard let contents = model.contents else { return }
        pending = { [weak self] in self?.unpack(model, selection: selection, into: folder) }
        guard hasPassword(for: model) else { return }
        let toolbox = toolbox
        let url = model.url
        let password = model.usablePassword
        let trash = preferences.trashesUnpacked && selection.isEmpty
        run(.unpacking, archive: model) { report in
            let result = try await Extractor(toolbox: toolbox).extract(
                url, contents: contents, password: password, selection: selection.sorted(), into: folder,
                progress: report)
            // Only a complete, undamaged copy justifies throwing the archive away.
            if trash, result.damaged.isEmpty { try? FileManager.default.trashItem(at: url, resultingItemURL: nil) }
            return .unpacked(result, from: url)
        }
    }

    /// Makes a clean copy of an archive that would arrive broken on Windows.
    func repair(_ model: ArchiveModel) {
        guard let contents = model.contents else { return }
        pending = { [weak self] in self?.repair(model) }
        guard hasPassword(for: model) else { return }
        let toolbox = toolbox
        let url = model.url
        let password = model.usablePassword
        let name = ArchiveNaming.baseName(of: url) + " (Windows)"
        var options = PackingOptions(password: password)
        // Keep the kind of protection the recipient was expecting.
        if contents.windowsReport?.encryption == .zipCrypto { options.zipProtection = .zipCrypto }
        // ZIP cannot carry a password with Cyrillic letters.
        if let password, !PasswordCheck.check(password, for: .zip).isUsable { options.format = .sevenZip }
        let final = options
        run(.repairing, archive: model) { report in
            let archive = try await Extractor(toolbox: toolbox).repack(
                url, contents: contents, password: password, name: name, options: final, progress: report)
            return .packed(archive, password: final.effectivePassword, format: final.format, forWindows: true)
        }
    }

    /// Opens a single file without unpacking the rest.
    func preview(_ node: ArchiveNode, in model: ArchiveModel) {
        guard work == nil, !node.isDirectory, let contents = model.contents else { return }
        pending = { [weak self] in self?.preview(node, in: model) }
        guard hasPassword(for: model) else { return }
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("korobka-preview-\(UUID().uuidString)", isDirectory: true)
        guard (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil else {
            return
        }
        previews.append(folder)
        let toolbox = toolbox
        let url = model.url
        let password = model.usablePassword
        run(.previewing, archive: model) { report in
            let result = try await Extractor(toolbox: toolbox).extract(
                url, contents: contents, password: password, selection: [node.id], into: folder, progress: report)
            await MainActor.run { result.items.forEach { _ = NSWorkspace.shared.open($0) } }
            return nil
        }
    }

    /// The password has been typed: carry on with what needed it.
    func continueWithPassword() {
        pending?()
    }

    private func hasPassword(for model: ArchiveModel) -> Bool {
        guard model.contents?.isEncrypted == true, model.usablePassword == nil else { return true }
        model.asksForPassword = true
        return false
    }

    // MARK: Running

    func cancel() {
        running?.cancel()
    }

    func close() {
        cancel()
        previews.forEach { try? FileManager.default.removeItem(at: $0) }
        previews = []
    }

    /// Shows progress while `operation` runs, then its outcome. `nil` means
    /// there is nothing to show and the previous screen stays.
    private func run(
        _ kind: Work.Kind, archive: ArchiveModel? = nil,
        _ operation: @escaping @Sendable (@escaping WorkProgress) async throws -> Outcome?
    ) {
        guard self.work == nil else { return }
        let work = Work(kind)
        self.work = work
        let relay = ProgressRelay(work)
        running = Task {
            do {
                let outcome = try await operation { relay.report($0, $1) }
                archive?.acceptPassword()
                if let outcome { finish(outcome) }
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
            self.work = nil
            running = nil
        }
    }

    private func finish(_ outcome: Outcome) {
        screen = .done(outcome)
        if preferences.revealsResult { outcome.reveal() }
        // Long jobs end while the user is elsewhere.
        if !NSApp.isActive { NSApp.requestUserAttention(.informationalRequest) }
    }
}

extension Outcome {
    var files: [URL] {
        switch self {
        case .packed(let archive, _, _, _): archive.files
        case .unpacked(let result, _): result.items
        }
    }

    @MainActor
    func reveal() {
        NSWorkspace.shared.activateFileViewerSelecting(files)
    }
}

/// Passes progress from engine threads to the main actor, a few times a second
/// rather than for every block of data.
private final class ProgressRelay: @unchecked Sendable {
    private let work: Work
    private let lock = NSLock()
    private var last = ContinuousClock.now - .seconds(1)
    private var lastPhase: WorkPhase?

    init(_ work: Work) {
        self.work = work
    }

    func report(_ phase: WorkPhase, _ progress: EngineProgress) {
        let now = ContinuousClock.now
        let isDue = lock.withLock {
            guard phase != lastPhase || now - last > .milliseconds(80) else { return false }
            last = now
            lastPhase = phase
            return true
        }
        guard isDue else { return }
        Task { @MainActor [work] in work.update(phase, progress) }
    }
}
