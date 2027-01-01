import Foundation
import KorobkaCore

public struct ExtractionResult: Sendable, Equatable {
    public let items: [URL]
    public let damaged: [String]
    /// Links leading outside of what was unpacked.
    public let removedLinks: Int
}

public struct Extractor: Sendable {
    private let toolbox: Toolbox
    private let runner = ToolRunner()

    public init(toolbox: Toolbox) {
        self.toolbox = toolbox
    }

    /// Never replaces existing files. Several top-level items get a folder named
    /// after the archive.
    ///
    /// - Parameter selection: paths in the archive; empty means everything.
    public func extract(
        _ archive: URL, contents: ArchiveContents, password: String?, selection: [String] = [], into folder: URL,
        progress: @escaping WorkProgress = { _, _ in }
    ) async throws -> ExtractionResult {
        let work = try WorkFolder(besideResultIn: folder)
        defer { work.remove() }

        let selection = Self.withoutNested(selection)
        let outcome = try await unpack(
            archive, contents: contents, password: password, selection: selection, to: work.path, progress: progress)

        var ready: [(path: String, name: String)] = []
        if !selection.isEmpty {
            ready = selection.compactMap(Self.location).map {
                (work.path + "/" + $0, ($0 as NSString).lastPathComponent)
            }
        } else {
            let names = (PosixFile.names(in: work.path) ?? []).filter { !MacJunk.isJunk(name: $0) }
            if names.count == 1 {
                ready = [(work.path + "/" + names[0], names[0])]
            } else if names.count > 1 {
                ready = [(work.path, ArchiveNaming.baseName(of: archive))]
            }
        }

        let quarantine = Quarantine(of: archive)
        var removedLinks = outcome.ignoredLinks
        var items: [URL] = []
        for (path, name) in ready {
            var tree = UnpackedTree(path, quarantine: quarantine)
            try tree.secure()
            removedLinks += tree.removedLinks
            guard PosixFile.exists(path) else { continue }
            items.append(try Placement.move(path, into: folder.path, as: name))
            if path == work.path { chmod(items[0].path, 0o755) }
        }
        guard !items.isEmpty else { throw outcome.damaged.isEmpty ? ArchiveError.nothingToPack : .damaged }
        return ExtractionResult(items: items, damaged: outcome.damaged, removedLinks: removedLinks)
    }

    /// Unpacks to a temporary folder and packs again.
    public func repack(
        _ archive: URL, contents: ArchiveContents, password: String?, name: String, into folder: URL,
        options: PackingOptions,
        progress: @escaping WorkProgress = { _, _ in }
    ) async throws -> PackedArchive {
        let work = try WorkFolder()
        defer { work.remove() }
        let outcome = try await unpack(
            archive, contents: contents, password: password, selection: [], to: work.path, progress: progress)
        guard outcome.damaged.isEmpty else { throw ArchiveError.damaged }
        var tree = UnpackedTree(work.path, quarantine: nil)
        try tree.secure()

        let sources = (PosixFile.names(in: work.path) ?? []).sorted().map {
            URL(fileURLWithPath: work.path + "/" + $0)
        }
        let plan = try PackingPlanner.plan(for: sources, audience: options.audience)
        return try await Packer(toolbox: toolbox).pack(
            plan, sources: sources, name: name, into: folder, options: options, progress: progress)
    }

    private struct Outcome {
        var damaged: [String] = []
        var ignoredLinks = 0
    }

    private func unpack(
        _ archive: URL, contents: ArchiveContents, password: String?, selection: [String], to folder: String,
        progress: @escaping WorkProgress
    ) async throws -> Outcome {
        progress(.unpacking, EngineProgress(fraction: 0))

        var listFolder: WorkFolder?
        defer { listFolder?.remove() }
        var listFile: String?
        if !selection.isEmpty {
            let folder = try WorkFolder()
            listFolder = folder
            let path = folder.path + "/files.txt"
            try Data(selection.joined(separator: "\n").utf8).write(to: URL(fileURLWithPath: path))
            listFile = path
        }

        let stages: [ToolRunner.Stage] =
            contents.isCompressedTar
            ? [
                .init(executable: toolbox.engine, arguments: EngineCommand.decompressStream(archive.path)),
                .init(
                    executable: toolbox.engine,
                    arguments: EngineCommand.extractTarStream(to: folder, listFile: listFile)),
            ]
            : [
                .init(
                    executable: toolbox.engine,
                    arguments: EngineCommand.extract(
                        archive.path, to: folder, codePage: contents.codePage, listFile: listFile))
            ]
        let result = try await runner.run(stages, password: password) { progress(.unpacking, $0) }

        var outcome = Outcome()
        let ignored = EngineDiagnosis.ignoredLinks(in: result.messages)
        outcome.ignoredLinks = ignored.count
        ignored.forEach { Self.removePlaceholder(of: $0, in: folder) }
        if result.status != 0, !EngineDiagnosis.hasOnlyIgnoredLinks(result.messages) {
            let error = EngineDiagnosis.error(status: result.status, output: result.messages)
            outcome.damaged = EngineDiagnosis.skippedFiles(in: result.messages)
            guard error == .damaged, !outcome.damaged.isEmpty, outcome.damaged.count < contents.fileCount else {
                throw error
            }
        }
        return outcome
    }

    /// The engine leaves an empty file in place of a link it has refused. Its
    /// message is `path : target`, and both may contain the separator.
    private static func removePlaceholder(of message: String, in folder: String) {
        var end = message.startIndex
        while let separator = message.range(of: " : ", range: end..<message.endIndex) {
            end = separator.upperBound
            guard let path = location(of: String(message[..<separator.lowerBound])).map({ folder + "/" + $0 }),
                let info = PosixFile.info(path, followingLinks: false), info.kind == .file, info.size == 0
            else { continue }
            unlink(path)
            return
        }
    }

    /// The engine drops `..` from paths. Taken literally, such a path would point at
    /// the user's own files.
    static func location(of path: String) -> String? {
        let parts = path.split(separator: "/").filter { $0 != "." && $0 != ".." }
        return parts.isEmpty ? nil : parts.joined(separator: "/")
    }

    static func withoutNested(_ paths: [String]) -> [String] {
        let chosen = Set(paths)
        return paths.filter { path in
            var parent = path
            while let slash = parent.lastIndex(of: "/") {
                parent = String(parent[..<slash])
                if chosen.contains(parent) { return false }
            }
            return true
        }
    }
}
