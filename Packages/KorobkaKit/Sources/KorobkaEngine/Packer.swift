import Foundation
import KorobkaCore

public enum WorkPhase: Sendable, Equatable {
    case preparing, packing, checking, unpacking
}

public typealias WorkProgress = @Sendable (WorkPhase, EngineProgress) -> Void

public struct PackedArchive: Sendable, Equatable {
    /// More than one when the archive is split into parts.
    public let files: [URL]
    public let size: Int64
    public let originalSize: Int64
    public let fileCount: Int
    /// An attempt to open the archive without its password has failed.
    public let isProtected: Bool
    /// For ZIP: what a Windows user could still trip over. Empty is good.
    public let remainingProblems: Set<ZipReport.Problem>
}

public struct Packer: Sendable {
    private let toolbox: Toolbox
    private let runner = ToolRunner()

    public init(toolbox: Toolbox) {
        self.toolbox = toolbox
    }

    /// - Parameters:
    ///   - sources: the files the plan was made from.
    ///   - name: archive name without an extension.
    ///
    /// The archive is read back in full before it gets its name. If it has a
    /// password, it is also opened without one, and that has to fail.
    public func pack(
        _ plan: PackingPlan, sources: [URL], name: String, into folder: URL,
        options: PackingOptions, progress: @escaping WorkProgress = { _, _ in }
    ) async throws -> PackedArchive {
        guard !plan.items.isEmpty else { throw ArchiveError.nothingToPack }
        // Formats encrypt the contents of files, and a folder has none.
        if options.effectivePassword != nil, plan.fileCount == 0 { throw ArchiveError.nothingToProtect }
        progress(.preparing, EngineProgress())

        let output = try WorkFolder(besideResultIn: folder)
        defer { output.remove() }

        if options.audience == .macOnly { try rejectDuplicates(sources) }
        // Only the built-in writer goes by the plan; RARLAB's tool reads whole folders.
        let isPartial = options.audience == .macOnly && !plan.excluded.isEmpty
        if options.format == .rar, toolbox.rar == nil || isPartial {
            try await BlockingWork.run { work in
                try RarWriter.write(plan.items, into: output.path, options: options, work: work) {
                    progress(.packing, $0)
                }
            }
        } else {
            // For Windows the engine sees a staged tree; for Mac, the files themselves.
            let stage = options.audience == .everyone ? try Stage(plan) : nil
            defer { stage?.folder.remove() }
            let inputs = stage == nil ? sources.map { $0.path.trimmingSuffix("/") } : ["."]
            let work = output.path + "/archive." + options.format.fileExtension
            let lists = isPartial ? try WorkFolder() : nil
            defer { lists?.remove() }
            let excluded = lists.map { $0.path + "/excluded.txt" }
            if let excluded {
                try Data(plan.excluded.joined(separator: "\n").utf8).write(to: URL(fileURLWithPath: excluded))
            }
            try await create(work, inputs: inputs, excluded: excluded, in: stage?.folder.path, options: options) {
                progress(.packing, $0)
            }
        }

        let parts = try partNames(in: output.path)
        guard let first = parts.first else { throw ArchiveError.failed("No archive was created") }
        progress(.checking, EngineProgress(fraction: 0))
        try await test(output.path + "/" + first, password: options.effectivePassword) { progress(.checking, $0) }
        if options.effectivePassword != nil { try await confirmProtection(of: output.path + "/" + first) }

        let report =
            options.format == .zip && parts.count == 1
            ? ZipReport.read(URL(fileURLWithPath: output.path + "/" + first)) : nil
        let files = try place(parts, from: output.path, named: name, into: folder.path)
        return PackedArchive(
            files: files,
            size: files.reduce(0) { $0 + (PosixFile.info($1.path, followingLinks: true)?.size ?? 0) },
            originalSize: plan.totalSize,
            fileCount: plan.fileCount,
            isProtected: options.effectivePassword != nil,
            remainingProblems: options.audience == .everyone ? report?.problems ?? [] : []
        )
    }

    /// The name an archive will get in this folder, where the wanted one may
    /// already be taken.
    public static func freeName(for name: String, format: ArchiveFormat, in folder: URL) -> String {
        Placement.freeName(WindowsNames.fixed(name), suffixes: ["." + format.fileExtension], in: folder.path)
    }

    func test(
        _ archive: String, password: String?, onProgress: @escaping @Sendable (EngineProgress) -> Void = { _ in }
    ) async throws {
        let result = try await runner.run(
            [.init(executable: toolbox.engine, arguments: EngineCommand.test(archive))],
            password: password, onProgress: onProgress)
        guard result.status == 0 else {
            throw EngineDiagnosis.error(status: result.status, output: result.messages)
        }
    }

    /// Does what a stranger would do: opens the archive without a password.
    func confirmProtection(of archive: String) async throws {
        let contents: ArchiveContents
        do {
            contents = try await ArchiveReader(toolbox: toolbox).read(URL(fileURLWithPath: archive))
        } catch ArchiveError.passwordRequired, ArchiveError.wrongPassword {
            return  // Even the names are out of reach.
        }
        let files = contents.entries.filter { !$0.isDirectory && !$0.isLink }
        guard !files.isEmpty, files.allSatisfy(\.isEncrypted) else { throw ArchiveError.notProtected }

        let result = try await runner.run([
            .init(executable: toolbox.engine, arguments: EngineCommand.test(archive))
        ])
        guard result.status != 0 else { throw ArchiveError.notProtected }
    }

    private func create(
        _ archive: String, inputs: [String], excluded: String?, in folder: String?, options: PackingOptions,
        onProgress: @escaping ToolRunner.ProgressHandler
    ) async throws {
        let stages: [ToolRunner.Stage]
        switch options.format {
        case .zip, .sevenZip:
            stages = [
                .init(
                    executable: toolbox.engine,
                    arguments: EngineCommand.pack(
                        to: archive, inputs: inputs, options: options, excluded: excluded))
            ]
        case .tarGzip:
            stages = [
                .init(
                    executable: toolbox.engine,
                    arguments: EngineCommand.tarStream(inputs: inputs, options: options, excluded: excluded)),
                .init(executable: toolbox.engine, arguments: EngineCommand.gzip(to: archive, level: options.level)),
            ]
        case .rar:
            guard let rar = toolbox.rar else { throw ArchiveError.engineMissing }
            stages = [
                .init(
                    executable: rar,
                    arguments: EngineCommand.rarPack(to: archive, inputs: inputs, options: options))
            ]
        }
        let result = try await runner.run(
            stages, in: folder ?? "/", password: options.effectivePassword, onProgress: onProgress)
        guard result.status == 0 else {
            throw EngineDiagnosis.error(status: result.status, output: result.messages)
        }
    }

    /// The engine refuses two inputs with one name; say so before starting.
    private func rejectDuplicates(_ sources: [URL]) throws(ArchiveError) {
        var names: Set<String> = []
        for source in sources where !names.insert(source.lastPathComponent).inserted {
            throw .duplicateNames(source.lastPathComponent)
        }
    }

    private func partNames(in folder: String) throws -> [String] {
        (PosixFile.names(in: folder) ?? []).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Renames `archive.zip`, `archive.zip.001`… to the chosen name.
    private func place(_ parts: [String], from work: String, named name: String, into folder: String) throws -> [URL] {
        var suffixes = parts.map { String($0.dropFirst("archive".count)) }
        // Asked to split, but everything fit into one part.
        if suffixes.count == 1 {
            suffixes[0] = suffixes[0].replacingOccurrences(
                of: #"\.part\d+(?=\.rar$)|\.001$"#, with: "", options: .regularExpression)
        }

        let base = Placement.freeName(WindowsNames.fixed(name), suffixes: suffixes, in: folder)
        return try zip(parts, suffixes).map { part, suffix in
            let target = folder + "/" + base + suffix
            try PosixFile.move(work + "/" + part, to: target)
            return URL(fileURLWithPath: target)
        }
    }
}
