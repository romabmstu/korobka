import Foundation
import KorobkaCore

public struct ExtractionResult: Sendable, Equatable {
    /// What appeared in the destination folder.
    public let items: [URL]
    /// Files the engine could not restore; everything else is fine.
    public let damaged: [String]
    /// Links leading outside the archive, removed for safety.
    public let removedLinks: Int
}

public struct Extractor: Sendable {
    private let toolbox: Toolbox
    private let runner = ToolRunner()

    public init(toolbox: Toolbox) {
        self.toolbox = toolbox
    }

    /// Unpacks next to other files without ever overwriting them.
    ///
    /// One item inside goes straight to the folder; several get a folder named
    /// after the archive, so the contents do not spill over the desktop.
    ///
    /// - Parameter selection: paths inside the archive; empty means everything.
    public func extract(
        _ archive: URL, contents: ArchiveContents, password: String?, selection: [String] = [], into folder: URL,
        progress: @escaping WorkProgress = { _, _ in }
    ) async throws -> ExtractionResult {
        let work = try WorkFolder(besideResultIn: folder)
        defer { work.remove() }

        let selection = Self.withoutNested(selection)
        let outcome = try await unpack(
            archive, contents: contents, password: password, selection: selection, to: work.path, progress: progress)

        var items: [URL] = []
        if !selection.isEmpty {
            for path in selection where PosixFile.exists(work.path + "/" + path) {
                let name = path.split(separator: "/").last.map(String.init) ?? path
                items.append(try Placement.move(work.path + "/" + path, into: folder.path, as: name))
            }
        } else {
            let names = (PosixFile.names(in: work.path) ?? []).filter { !MacJunk.isJunk(name: $0) }
            if names.count == 1 {
                items = [try Placement.move(work.path + "/" + names[0], into: folder.path, as: names[0])]
            } else if names.count > 1 {
                items = [try Placement.move(work.path, into: folder.path, as: ArchiveNaming.baseName(of: archive))]
                chmod(items[0].path, 0o755)
            }
        }
        guard !items.isEmpty else { throw outcome.damaged.isEmpty ? ArchiveError.nothingToPack : .damaged }
        return ExtractionResult(items: items, damaged: outcome.damaged, removedLinks: outcome.removedLinks)
    }

    /// Unpacks into a temporary folder and packs again for Windows.
    public func repack(
        _ archive: URL, contents: ArchiveContents, password: String?, name: String, options: PackingOptions,
        progress: @escaping WorkProgress = { _, _ in }
    ) async throws -> PackedArchive {
        let work = try WorkFolder()
        defer { work.remove() }
        let outcome = try await unpack(
            archive, contents: contents, password: password, selection: [], to: work.path, progress: progress)
        guard outcome.damaged.isEmpty else { throw ArchiveError.damaged }

        let sources = (PosixFile.names(in: work.path) ?? []).sorted().map {
            URL(fileURLWithPath: work.path + "/" + $0)
        }
        let plan = try PackingPlanner.plan(for: sources, audience: options.audience)
        return try await Packer(toolbox: toolbox).pack(
            plan, sources: sources, name: name, into: archive.deletingLastPathComponent(), options: options,
            progress: progress)
    }

    private struct Outcome {
        var damaged: [String] = []
        var removedLinks = 0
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
        if result.status != 0, !EngineDiagnosis.hasOnlyIgnoredLinks(result.messages) {
            let error = EngineDiagnosis.error(status: result.status, output: result.messages)
            outcome.damaged = EngineDiagnosis.skippedFiles(in: result.messages)
            // With some files broken the rest is still worth having.
            guard error == .damaged, !outcome.damaged.isEmpty, outcome.damaged.count < contents.fileCount else {
                throw error
            }
        }

        let quarantine = Quarantine(of: archive)
        if quarantine != nil || contents.entries.contains(where: \.isLink) {
            outcome.removedLinks = Self.tidy(folder, root: folder, quarantine: quarantine)
        }
        return outcome
    }

    /// Passes the "downloaded from the Internet" mark on to the files and makes
    /// sure no link leads out of the folder.
    private static func tidy(_ folder: String, root: String, quarantine: Quarantine?) -> Int {
        var removed = 0
        for name in PosixFile.names(in: folder) ?? [] {
            let path = folder + "/" + name
            guard let info = PosixFile.info(path, followingLinks: false) else { continue }
            quarantine?.apply(to: path)
            switch info.kind {
            case .directory: removed += tidy(path, root: root, quarantine: quarantine)
            case .link: if !secureLink(path, in: folder, root: root) { removed += 1 }
            default: break
            }
        }
        return removed
    }

    private static func secureLink(_ path: String, in folder: String, root: String) -> Bool {
        guard let target = PosixFile.linkTarget(path) else { return true }
        let absolute = normalized(target.hasPrefix("/") ? target : folder + "/" + target)
        guard absolute == root || absolute.hasPrefix(root + "/") else {
            unlink(path)
            return false
        }
        // The folder is about to move; absolute links would break.
        if target.hasPrefix("/") {
            let up = folder.dropFirst(root.count).split(separator: "/").map { _ in ".." }
            let down = absolute.dropFirst(root.count).split(separator: "/").map(String.init)
            unlink(path)
            try? PosixFile.makeLink(at: path, to: (up + down).joined(separator: "/"))
        }
        return true
    }

    /// Resolves `.` and `..` by text alone, without touching the disk.
    private static func normalized(_ path: String) -> String {
        var parts: [Substring] = []
        for part in path.split(separator: "/") where part != "." {
            if part == ".." { _ = parts.popLast() } else { parts.append(part) }
        }
        return "/" + parts.joined(separator: "/")
    }

    /// Drops files already covered by a selected folder.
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
