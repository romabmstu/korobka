import Foundation
import KorobkaCore

/// Lists what is inside an archive.
public struct ArchiveReader: Sendable {
    private let toolbox: Toolbox
    private let runner = ToolRunner()

    public init(toolbox: Toolbox) {
        self.toolbox = toolbox
    }

    /// - Parameters:
    ///   - codePage: encoding of unmarked ZIP names; detected when `nil`.
    ///   - fallback: used when detection has nothing to go on.
    public func read(
        _ archive: URL, password: String? = nil, codePage: CodePage? = nil, fallback: CodePage = .dosCyrillic
    ) async throws -> ArchiveContents {
        let report = ZipReport.read(archive)
        var encoding: CodePage?
        if let report, !report.unmarkedNames.isEmpty {
            encoding = codePage ?? CodePage.detect(report.unmarkedNames, fallback: fallback)
        }

        let listing = try await list(archive, password: password, codePage: encoding)
        var contents = ArchiveContents(
            type: listing.type, method: listing.method, entries: listing.entries, codePage: encoding,
            windowsReport: report, comment: listing.comment)

        if ArchiveNaming.isCompressedTar(archive, listing: listing) {
            let inner = try await listTar(inside: archive)
            contents.entries = inner.entries
            contents.isCompressedTar = true
        }
        return contents
    }

    private func list(_ archive: URL, password: String?, codePage: CodePage?) async throws -> ListingParser.Listing {
        let result = try await runner.run(
            [.init(executable: toolbox.engine, arguments: EngineCommand.list(archive.path, codePage: codePage))],
            password: password)
        let listing = ListingParser.parse(result.output)
        // A damaged archive may still list most of its files.
        guard result.status == 0 || !listing.entries.isEmpty else {
            throw EngineDiagnosis.error(status: result.status, output: result.messages)
        }
        return listing
    }

    private func listTar(inside archive: URL) async throws -> ListingParser.Listing {
        let result = try await runner.run([
            .init(executable: toolbox.engine, arguments: EngineCommand.decompressStream(archive.path)),
            .init(executable: toolbox.engine, arguments: EngineCommand.listTarStream()),
        ])
        let listing = ListingParser.parse(result.output)
        guard result.status == 0 || !listing.entries.isEmpty else {
            throw EngineDiagnosis.error(status: result.status, output: result.messages)
        }
        return listing
    }
}

public enum ArchiveNaming {
    private static let extensions: Set<String> = [
        "zip", "zipx", "7z", "rar", "tar", "gz", "tgz", "bz2", "tbz", "tbz2", "xz", "txz", "zst", "tzst", "lzma",
        "cab", "iso", "wim", "arj", "lzh", "lha", "cpio", "deb", "rpm", "xar", "z",
    ]
    private static let compressors: Set<String> = ["gz", "bz2", "xz", "zst", "lzma", "z"]
    private static let compressedTars: Set<String> = ["tgz", "tbz", "tbz2", "txz", "tzst", "taz"]

    public static func isArchive(_ url: URL) -> Bool {
        extensions.contains(url.pathExtension.lowercased()) || isPart(url.lastPathComponent)
    }

    /// `Report.tar.gz` and `Report.part1.rar` are both "Report".
    public static func baseName(of url: URL) -> String {
        var name = url.lastPathComponent
        if name.range(of: #"\.\d{3}$"#, options: .regularExpression) != nil { name.removeLast(4) }
        let ext = (name as NSString).pathExtension.lowercased()
        guard extensions.contains(ext) || compressedTars.contains(ext) || isPart(name) else { return name }
        name = (name as NSString).deletingPathExtension
        if compressors.contains(ext), name.lowercased().hasSuffix(".tar") { name.removeLast(4) }
        if ext == "rar", let part = name.range(of: #"\.part\d+$"#, options: [.regularExpression, .caseInsensitive]) {
            name.removeSubrange(part)
        }
        return name.isEmpty ? url.lastPathComponent : name
    }

    /// People open whichever part they click first; the engine needs number one.
    public static func firstVolume(of url: URL) -> URL {
        let name = url.lastPathComponent
        let folder = url.deletingLastPathComponent()
        var candidate: String?

        if let digits = name.range(of: #"(?<=\.part)\d+(?=\.rar$)"#, options: [.regularExpression, .caseInsensitive]) {
            let width = name.distance(from: digits.lowerBound, to: digits.upperBound)
            candidate = name.replacingCharacters(in: digits, with: String(repeating: "0", count: width - 1) + "1")
        } else if let digits = name.range(of: #"(?<=\.)\d{3}$"#, options: .regularExpression) {
            candidate = name.replacingCharacters(in: digits, with: "001")
        } else if let part = name.range(of: #"(?<=\.)[rz]\d{2}$"#, options: [.regularExpression, .caseInsensitive]) {
            candidate = name.replacingCharacters(in: part, with: name[part].lowercased().hasPrefix("r") ? "rar" : "zip")
        }
        // "part10" may belong to "part01" or to "part1".
        let unpadded = name.replacingOccurrences(
            of: #"\.part\d+\.rar$"#, with: ".part1.rar", options: [.regularExpression, .caseInsensitive])
        return [candidate, unpadded].compactMap { $0 }
            .map { folder.appendingPathComponent($0) }
            .first { PosixFile.exists($0.path) } ?? url
    }

    static func isCompressedTar(_ url: URL, listing: ListingParser.Listing) -> Bool {
        guard listing.entries.count == 1, let only = listing.entries.first else { return false }
        let compressed: Set<String> = ["gzip", "bzip2", "xz", "zstd", "lzma", "lzma86", "z"]
        guard compressed.contains(listing.type.lowercased()) else { return false }
        return compressedTars.contains(url.pathExtension.lowercased()) || only.path.lowercased().hasSuffix(".tar")
            || (url.deletingPathExtension().lastPathComponent.lowercased().hasSuffix(".tar"))
    }

    private static func isPart(_ name: String) -> Bool {
        name.range(
            of: #"\.(zip|7z|rar|tar|gz)\.\d{3}$|\.[rz]\d{2}$"#, options: [.regularExpression, .caseInsensitive]) != nil
    }
}
