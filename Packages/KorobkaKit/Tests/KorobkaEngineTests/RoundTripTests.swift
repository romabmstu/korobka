import Foundation
import KorobkaCore
import TestSupport
import Testing

@testable import KorobkaEngine

/// Tests that run the real engine. Build it with `make engine`, or point
/// `KOROBKA_ENGINE` at any 7zz with Korobka's patch.
enum TestTools {
    static let toolbox: Toolbox? = {
        let environment = ProcessInfo.processInfo.environment
        let repository = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let candidates = [environment["KOROBKA_ENGINE"], repository.path + "/Vendor/7zip/bin/7zz"].compactMap { $0 }
        guard let engine = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            return nil
        }
        return Toolbox(engine: URL(fileURLWithPath: engine), rar: Toolbox.installedRar())
    }()

    static var hasEngine: Bool { toolbox != nil }
    static var hasRar: Bool { toolbox?.rar != nil }
}

/// A scratch folder removed when the test ends.
final class Scratch {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("korobka-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: url) }

    @discardableResult
    func write(_ path: String, _ content: String = "данные") throws -> URL {
        let full = url.path + "/" + path
        var folder = url.path
        for part in path.split(separator: "/").dropLast() {
            folder += "/" + part
            if !PosixFile.exists(folder) { try PosixFile.makeDirectory(folder) }
        }
        // POSIX, to keep decomposed names decomposed.
        let descriptor = open(full, O_CREAT | O_WRONLY | O_TRUNC, 0o644)
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        try handle.write(contentsOf: Data(content.utf8))
        return URL(fileURLWithPath: full)
    }

    /// Bytes that do not compress.
    func random(_ name: String, count: Int) throws -> URL {
        var generator = SystemRandomNumberGenerator()
        let words = (0..<(count / 8 + 1)).map { _ in generator.next() as UInt64 }
        let file = url.appendingPathComponent(name)
        try words.withUnsafeBytes { Data($0.prefix(count)) }.write(to: file)
        return file
    }

    func names(_ path: String = "") -> [String] {
        (PosixFile.names(in: path.isEmpty ? url.path : url.path + "/" + path) ?? []).sorted()
    }

    func read(_ path: String) -> String? {
        FileManager.default.contents(atPath: url.path + "/" + path).map { String(decoding: $0, as: UTF8.self) }
    }

    func folder(_ name: String) throws -> URL {
        try PosixFile.makeDirectory(url.path + "/" + name)
        return URL(fileURLWithPath: url.path + "/" + name)
    }
}

@Suite(.enabled(if: TestTools.hasEngine)) struct RoundTripTests {
    let toolbox: Toolbox
    let scratch: Scratch

    init() throws {
        toolbox = try #require(TestTools.toolbox)
        scratch = try Scratch()
    }

    private func pack(
        _ sources: [URL], name: String = "Архив", options: PackingOptions = .init(), into folder: URL? = nil
    ) async throws -> PackedArchive {
        let plan = try PackingPlanner.plan(for: sources, audience: options.audience)
        return try await Packer(toolbox: toolbox).pack(
            plan, sources: sources, name: name, into: folder ?? scratch.url, options: options)
    }

    private func unpack(
        _ archive: URL, password: String? = nil, selection: [String] = [], into folder: URL
    ) async throws -> ExtractionResult {
        let contents = try await ArchiveReader(toolbox: toolbox).read(archive, password: password)
        return try await Extractor(toolbox: toolbox).extract(
            archive, contents: contents, password: password, selection: selection, into: folder)
    }

    // MARK: Windows

    @Test func zipIsReadyForWindows() async throws {
        let decomposed = "Йогурт и ёж.txt".decomposedStringWithCanonicalMapping
        try scratch.write("Проект/\(decomposed)")
        try scratch.write("Проект/Вопрос?.txt")
        try scratch.write("Проект/aux.txt")
        try scratch.write("Проект/.DS_Store")
        let source = scratch.url.appendingPathComponent("Проект")

        let archive = try await pack([source])
        #expect(archive.files.map(\.lastPathComponent) == ["Архив.zip"])
        #expect(archive.remainingProblems.isEmpty)
        #expect(archive.fileCount == 3)

        let report = try #require(ZipReport.read(archive.files[0]))
        #expect(report.unmarkedNames.isEmpty)
        #expect(report.problems.isEmpty)

        let contents = try await ArchiveReader(toolbox: toolbox).read(archive.files[0])
        let bytes = Set(contents.entries.map { Array($0.path.utf8) })
        #expect(bytes.contains(Array("Проект/Йогурт и ёж.txt".utf8)))
        #expect(bytes.contains(Array("Проект/Вопрос_.txt".utf8)))
        #expect(bytes.contains(Array("Проект/_aux.txt".utf8)))
        #expect(contents.entries.count == 4)

        // The originals are untouched.
        #expect(scratch.names("Проект").count == 4)
        #expect(scratch.names("Проект").contains { Array($0.utf8) == Array(decomposed.utf8) })
    }

    @Test func namesDifferingInCaseBothSurvive() async throws {
        let first = try scratch.write("a/Readme.txt", "1")
        let second = try scratch.write("b/README.TXT", "2")
        let plan = try PackingPlanner.plan(for: [first, second], audience: .everyone)
        #expect(plan.items.map(\.path) == ["Readme.txt", "README (2).TXT"])
        #expect(plan.renames.first?.issues == [.clash])
    }

    @Test func archiveNameIsComposed() async throws {
        let source = try scratch.write("a.txt")
        let archive = try await pack([source], name: "Мой отчёт".decomposedStringWithCanonicalMapping)
        #expect(scratch.names().contains { Array($0.utf8) == Array("Мой отчёт.zip".utf8) })
        #expect(archive.files.count == 1)
    }

    @Test func linksBecomeFiles() async throws {
        try scratch.write("Папка/файл.txt", "текст")
        let root = scratch.url.path + "/Папка"
        try PosixFile.makeLink(at: root + "/ссылка.txt", to: "файл.txt")
        try PosixFile.makeLink(at: root + "/нигде", to: "/нет/такого")
        try PosixFile.makeLink(at: root + "/по кругу", to: root)

        let source = scratch.url.appendingPathComponent("Папка")
        let plan = try PackingPlanner.plan(for: [source], audience: .everyone)
        #expect(plan.skippedLinks.count == 2)

        let archive = try await pack([source])
        let target = try scratch.folder("out")
        _ = try await unpack(archive.files[0], into: target)
        #expect(scratch.read("out/Папка/ссылка.txt") == "текст")
        let link = PosixFile.info(target.path + "/Папка/ссылка.txt", followingLinks: false)
        #expect(link?.kind == .file)
    }

    @Test func macModeKeepsLinks() async throws {
        try scratch.write("App.app/Contents/Versions/A/lib", "x")
        try PosixFile.makeLink(at: scratch.url.path + "/App.app/Contents/Versions/Current", to: "A")
        let source = scratch.url.appendingPathComponent("App.app")
        let plan = try PackingPlanner.plan(for: [source], audience: .macOnly)
        #expect(plan.isMacSoftware)

        let archive = try await pack([source], options: .init(audience: .macOnly))
        let target = try scratch.folder("out")
        _ = try await unpack(archive.files[0], into: target)
        #expect(PosixFile.linkTarget(target.path + "/App.app/Contents/Versions/Current") == "A")
    }

    // MARK: Passwords

    @Test(arguments: [
        PackingOptions(format: .zip, password: "Correct-Horse-1", zipProtection: .aes256),
        PackingOptions(format: .zip, password: "Correct-Horse-1", zipProtection: .zipCrypto),
        PackingOptions(format: .sevenZip, password: "Надёжный пароль 1", hidesNames: false),
    ])
    func passwordProtects(_ options: PackingOptions) async throws {
        let source = try scratch.write("секрет.txt", "тайна")
        let archive = try await pack([source], options: options)
        let target = try scratch.folder("out")

        let contents = try await ArchiveReader(toolbox: toolbox).read(archive.files[0])
        #expect(contents.isEncrypted)
        await #expect(throws: ArchiveError.wrongPassword) {
            try await unpack(archive.files[0], password: "Wrong-Horse-1", into: target)
        }
        await #expect(throws: ArchiveError.passwordRequired) {
            try await unpack(archive.files[0], into: target)
        }
        #expect(scratch.names("out").isEmpty)

        _ = try await unpack(archive.files[0], password: options.password, into: target)
        #expect(scratch.read("out/секрет.txt") == "тайна")
    }

    @Test func hiddenNamesNeedThePassword() async throws {
        let source = try scratch.write("секрет.txt")
        let archive = try await pack([source], options: .init(format: .sevenZip, password: "Пароль-123"))
        let reader = ArchiveReader(toolbox: toolbox)
        await #expect(throws: ArchiveError.passwordRequired) { try await reader.read(archive.files[0]) }
        await #expect(throws: ArchiveError.wrongPassword) { try await reader.read(archive.files[0], password: "нет") }
        let contents = try await reader.read(archive.files[0], password: "Пароль-123")
        #expect(contents.entries.map(\.path) == ["секрет.txt"])
    }

    /// An empty folder cannot be encrypted: the archive would open for anyone.
    @Test(arguments: [ArchiveFormat.zip, .sevenZip, .rar])
    func emptyFolderCannotHavePassword(_ format: ArchiveFormat) async throws {
        let folder = try scratch.folder("Новая папка")
        await #expect(throws: ArchiveError.nothingToProtect) {
            try await pack([folder], options: .init(format: format, password: "Correct-Horse-1"))
        }
        #expect(scratch.names() == ["Новая папка"])

        let open = try await pack([folder])
        #expect(!open.isProtected)
    }

    /// Every combination on offer really stays shut, empty files included.
    @Test(arguments: [
        PackingOptions(format: .zip, password: "Correct-Horse-1", zipProtection: .aes256),
        PackingOptions(format: .zip, password: "Correct-Horse-1", zipProtection: .zipCrypto),
        PackingOptions(format: .sevenZip, password: "Correct-Horse-1"),
        PackingOptions(format: .rar, password: "Correct-Horse-1"),
    ])
    func protectionIsConfirmed(_ options: PackingOptions) async throws {
        try scratch.write("Папка/пустой.txt", "")
        try scratch.write("Папка/секрет.txt", "тайна")
        let source = scratch.url.appendingPathComponent("Папка")
        #expect(try await pack([source], options: options).isProtected)
    }

    @Test func unprotectedArchiveIsNoticed() async throws {
        let archive = try await pack([try scratch.write("открытка.txt")])
        await #expect(throws: ArchiveError.notProtected) {
            try await Packer(toolbox: toolbox).confirmProtection(of: archive.files[0].path)
        }
    }

    // MARK: Leaving files out

    @Test(arguments: ArchiveFormat.allCases, [Audience.everyone, .macOnly])
    func excludedFilesStayOut(_ format: ArchiveFormat, _ audience: Audience) async throws {
        try scratch.write("Папка/нужный.txt")
        try scratch.write("Папка/лишний?.txt")
        try scratch.write("Папка/Лишнее/ещё.txt")
        try scratch.write("Папка/Нужное/лишний?.txt")
        let source = scratch.url.appendingPathComponent("Папка")
        let plan = try PackingPlanner.plan(
            for: [source], audience: audience,
            excluding: [source.path + "/лишний?.txt", source.path + "/Лишнее"])
        let archive = try await Packer(toolbox: Toolbox(engine: toolbox.engine)).pack(
            plan, sources: [source], name: "Архив", into: scratch.url,
            options: .init(format: format, audience: audience))
        let contents = try await ArchiveReader(toolbox: toolbox).read(archive.files[0])
        let kept = audience == .everyone ? "Папка/Нужное/лишний_.txt" : "Папка/Нужное/лишний?.txt"
        #expect(Set(contents.entries.filter { !$0.isDirectory }.map(\.path)) == ["Папка/нужный.txt", kept])
        #expect(scratch.names("Папка").count == 4)
    }

    @Test func audienceFollowsTheContent() throws {
        try scratch.write("App.app/Contents/Info.plist")
        try scratch.write("Проект/build/deep/Tool.app/Contents/Info.plist")
        let app = scratch.url.appendingPathComponent("App.app")
        #expect(try PackingPlanner.plan(for: [app]).audience == .macOnly)
        #expect(try PackingPlanner.plan(for: [scratch.url.appendingPathComponent("Проект")]).audience == .everyone)
    }

    // MARK: RAR

    /// Without RARLAB's tool, whatever is installed on this machine.
    private var builtIn: Packer { Packer(toolbox: Toolbox(engine: toolbox.engine)) }

    private func packRar(_ sources: [URL], options: PackingOptions, name: String = "Архив") async throws
        -> PackedArchive
    {
        var options = options
        options.format = .rar
        let plan = try PackingPlanner.plan(for: sources, audience: options.audience)
        return try await builtIn.pack(plan, sources: sources, name: name, into: scratch.url, options: options)
    }

    @Test(arguments: [nil, "Пароль-123", "x"]) func rarRoundTrip(_ password: String?) async throws {
        try scratch.write("Папка/Йод и ёж.txt".decomposedStringWithCanonicalMapping, "текст")
        try scratch.write("Папка/Вопрос?.txt", "два")
        try scratch.write("Папка/пустой", "")
        try scratch.write("Папка/.DS_Store")
        _ = try scratch.folder("Папка/Пустая папка")
        let source = scratch.url.appendingPathComponent("Папка")

        let archive = try await packRar([source], options: .init(password: password))
        #expect(archive.files.map(\.lastPathComponent) == ["Архив.rar"])
        #expect(archive.isProtected == (password != nil))

        let reader = ArchiveReader(toolbox: toolbox)
        let target = try scratch.folder("out")
        if password != nil {
            await #expect(throws: ArchiveError.passwordRequired) { try await reader.read(archive.files[0]) }
            await #expect(throws: ArchiveError.wrongPassword) {
                try await reader.read(archive.files[0], password: "не тот")
            }
        }
        let contents = try await reader.read(archive.files[0], password: password)
        #expect(contents.type.lowercased().hasPrefix("rar"))
        #expect(
            Set(contents.entries.map { Array($0.path.utf8) })
                == Set(
                    ["Папка", "Папка/Йод и ёж.txt", "Папка/Вопрос_.txt", "Папка/пустой", "Папка/Пустая папка"]
                        .map { Array($0.utf8) }))
        _ = try await unpack(archive.files[0], password: password, into: target)
        #expect(scratch.read("out/Папка/Йод и ёж.txt") == "текст")
        #expect(scratch.read("out/Папка/Вопрос_.txt") == "два")
        #expect(scratch.read("out/Папка/пустой") == "")
    }

    @Test(arguments: [nil, "Пароль-123"]) func rarSplitsIntoParts(_ password: String?) async throws {
        // An odd length, so that padding and part borders do not line up.
        let source = try scratch.random("случайное.bin", count: 40_000_013)
        let small = try scratch.write("после.txt", "конец")
        let archive = try await packRar([source, small], options: .init(password: password, volumeSize: .mail))
        #expect(archive.files.map(\.lastPathComponent) == ["Архив.part1.rar", "Архив.part2.rar", "Архив.part3.rar"])
        for file in archive.files {
            #expect(try #require(PosixFile.info(file.path, followingLinks: false)).size <= 18_000_000)
        }
        #expect(ArchiveNaming.firstVolume(of: archive.files[2]) == archive.files[0])

        let target = try scratch.folder("out")
        _ = try await unpack(archive.files[0], password: password, into: target)
        #expect(scratch.read("out/Архив/после.txt") == "конец")
        #expect(
            try Data(contentsOf: target.appendingPathComponent("Архив/случайное.bin")) == Data(contentsOf: source))

        try FileManager.default.removeItem(at: archive.files[1])
        await #expect(throws: ArchiveError.self) {
            try await unpack(archive.files[0], password: password, into: target)
        }
    }

    @Test func smallRarIsNotSplit() async throws {
        let archive = try await packRar([try scratch.write("a.txt")], options: .init(volumeSize: .mail))
        #expect(archive.files.map(\.lastPathComponent) == ["Архив.rar"])
    }

    @Test func rarKeepsLinksForMac() async throws {
        try scratch.write("App.app/Contents/MacOS/run", "x")
        chmod(scratch.url.path + "/App.app/Contents/MacOS/run", 0o755)
        try PosixFile.makeLink(at: scratch.url.path + "/App.app/Contents/Current", to: "MacOS")
        let archive = try await packRar(
            [scratch.url.appendingPathComponent("App.app")], options: .init(audience: .macOnly))
        let target = try scratch.folder("out")
        _ = try await unpack(archive.files[0], into: target)
        #expect(PosixFile.linkTarget(target.path + "/App.app/Contents/Current") == "MacOS")
        let program = try #require(PosixFile.info(target.path + "/App.app/Contents/MacOS/run", followingLinks: false))
        #expect(program.mode & 0o777 == 0o755)
    }

    @Test func cancelledRarLeavesNothing() async throws {
        let source = scratch.url.appendingPathComponent("big.bin")
        try Data(count: 300_000_000).write(to: source)
        let packer = builtIn
        let folder = scratch.url
        let task = Task {
            let plan = try PackingPlanner.plan(for: [source], audience: .everyone)
            return try await packer.pack(
                plan, sources: [source], name: "x", into: folder, options: .init(format: .rar, password: "abc"))
        }
        try await Task.sleep(for: .milliseconds(100))
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(scratch.names() == ["big.bin"])
    }

    @Test(.enabled(if: TestTools.hasRar)) func rarWithInstalledTool() async throws {
        let source = try scratch.write("Папка/й.txt".precomposedStringWithCanonicalMapping, "rar")
            .deletingLastPathComponent()
        let options = PackingOptions(format: .rar, password: "Пароль-123")
        let archive = try await pack([source], options: options)
        let target = try scratch.folder("out")
        _ = try await unpack(archive.files[0], password: "Пароль-123", into: target)
        #expect(scratch.read("out/Папка/й.txt") == "rar")
    }

    // MARK: Formats

    @Test func tarGzipRoundTrip() async throws {
        try scratch.write("Папка/Отчёт.txt", "tar")
        let source = scratch.url.appendingPathComponent("Папка")
        let archive = try await pack([source], options: .init(format: .tarGzip))
        #expect(archive.files.map(\.lastPathComponent) == ["Архив.tar.gz"])

        let contents = try await ArchiveReader(toolbox: toolbox).read(archive.files[0])
        #expect(contents.isCompressedTar)
        #expect(contents.entries.map(\.path) == ["Папка", "Папка/Отчёт.txt"])
        let target = try scratch.folder("out")
        _ = try await unpack(archive.files[0], selection: ["Папка/Отчёт.txt"], into: target)
        #expect(scratch.read("out/Отчёт.txt") == "tar")
    }

    @Test func splitsIntoParts() async throws {
        // 40 MB make three parts of 18 MB.
        let source = try scratch.random("случайное.bin", count: 40_000_000)

        let options = PackingOptions(level: .fast, volumeSize: .mail)
        let archive = try await pack([source], options: options)
        #expect(archive.files.map(\.lastPathComponent) == ["Архив.zip.001", "Архив.zip.002", "Архив.zip.003"])

        #expect(ArchiveNaming.firstVolume(of: archive.files[2]) == archive.files[0])
        let target = try scratch.folder("out")
        let result = try await unpack(archive.files[0], into: target)
        #expect(result.items.map(\.lastPathComponent) == ["случайное.bin"])
        #expect(try Data(contentsOf: result.items[0]) == Data(contentsOf: source))

        try FileManager.default.removeItem(at: archive.files[1])
        await #expect(throws: ArchiveError.self) {
            try await unpack(archive.files[0], into: target)
        }
    }

    @Test func smallArchiveIsNotSplit() async throws {
        let archive = try await pack([try scratch.write("a.txt")], options: .init(volumeSize: .mail))
        #expect(archive.files.map(\.lastPathComponent) == ["Архив.zip"])
    }

    // MARK: Archives from elsewhere

    @Test(arguments: [(LegacyName.cp866, CodePage.dosCyrillic), (LegacyName.cp1251, .windowsCyrillic)])
    func readsWindowsNames(_ raw: [UInt8], _ expected: CodePage) async throws {
        var zip = ZipFixture()
        zip.add(raw, content: "привет")
        let archive = scratch.url.appendingPathComponent("с работы.zip")
        try zip.data.write(to: archive)

        let contents = try await ArchiveReader(toolbox: toolbox).read(archive)
        #expect(contents.codePage == expected)
        #expect(contents.entries.map(\.path) == [LegacyName.text])
        _ = try await unpack(archive, into: try scratch.folder("out"))
        #expect(scratch.read("out/" + LegacyName.text) == "привет")
    }

    @Test func repairsMacArchive() async throws {
        var zip = ZipFixture()
        zip.add("Отчёт й.txt".decomposedStringWithCanonicalMapping, content: "1")
        zip.add("__MACOSX/._Отчёт", content: "мусор")
        let archive = scratch.url.appendingPathComponent("сломанный.zip")
        try zip.data.write(to: archive)

        let contents = try await ArchiveReader(toolbox: toolbox).read(archive)
        #expect(contents.windowsReport?.problems.contains(.unmarkedNames) == true)
        let repaired = try await Extractor(toolbox: toolbox).repack(
            archive, contents: contents, password: nil, name: "сломанный (Windows)", into: scratch.url, options: .init()
        )
        let report = try #require(ZipReport.read(repaired.files[0]))
        #expect(report.problems.isEmpty)
        #expect(report.unmarkedNames.isEmpty)
        #expect(report.entryCount == 1)
    }

    // MARK: Unpacking

    @Test func neverOverwrites() async throws {
        let source = try scratch.write("a.txt", "новый")
        let archive = try await pack([source])
        let target = try scratch.folder("out")
        try scratch.write("out/a.txt", "старый")
        let result = try await unpack(archive.files[0], into: target)
        #expect(result.items.map(\.lastPathComponent) == ["a (2).txt"])
        #expect(scratch.read("out/a.txt") == "старый")
        #expect(scratch.read("out/a (2).txt") == "новый")

        let second = try await pack([source])
        #expect(second.files.map(\.lastPathComponent) == ["Архив (2).zip"])
    }

    @Test func severalItemsGetTheirOwnFolder() async throws {
        let archive = try await pack([try scratch.write("a.txt"), try scratch.write("b.txt")])
        let result = try await unpack(archive.files[0], into: try scratch.folder("out"))
        #expect(result.items.map(\.lastPathComponent) == ["Архив"])
        #expect(scratch.names("out/Архив") == ["a.txt", "b.txt"])
        #expect(scratch.names("out") == ["Архив"])
    }

    @Test func extractsOnlySelected() async throws {
        try scratch.write("П/a.txt")
        try scratch.write("П/Вложенная/b.txt")
        try scratch.write("П/[c]*.txt")
        let archive = try await pack([scratch.url.appendingPathComponent("П")], options: .init(audience: .macOnly))
        let target = try scratch.folder("out")
        let result = try await unpack(
            archive.files[0], selection: ["П/Вложенная", "П/Вложенная/b.txt", "П/[c]*.txt"], into: target)
        #expect(result.items.count == 2)
        #expect(scratch.names("out") == ["[c]*.txt", "Вложенная"])
        #expect(scratch.names("out/Вложенная") == ["b.txt"])
    }

    @Test func hostilePathsStayInside() async throws {
        var zip = ZipFixture()
        zip.add("../../наружу.txt")
        zip.add("/absolute.txt")
        zip.add("ok.txt")
        let archive = scratch.url.appendingPathComponent("evil.zip")
        try zip.data.write(to: archive)
        let result = try await unpack(archive, into: try scratch.folder("out"))
        #expect(result.items.map(\.lastPathComponent) == ["evil"])
        #expect(scratch.names("out") == ["evil"])
        #expect(scratch.names() == ["evil.zip", "out"])
    }

    @Test func selectingHostilePathTouchesNothingElse() async throws {
        try scratch.write("mine.txt", "моё")
        var zip = ZipFixture()
        zip.add("../../mine.txt", content: "чужое")
        zip.add("ok.txt")
        let archive = scratch.url.appendingPathComponent("evil.zip")
        try zip.data.write(to: archive)
        let result = try await unpack(archive, selection: ["../../mine.txt"], into: try scratch.folder("out"))
        #expect(scratch.read("mine.txt") == "моё")
        #expect(result.items.map(\.lastPathComponent) == ["mine.txt"])
        #expect(scratch.read("out/mine.txt") == "чужое")
    }

    /// `node_modules/.bin` and frameworks inside apps are full of such links.
    @Test func ordinaryLinksSurvive() async throws {
        try scratch.write("App/lib/tool.js")
        try scratch.write("App/Versions/A/Resources/icon.txt")
        _ = try scratch.folder("App/bin")
        let links = [
            "bin/tool": "../lib/tool.js", "Versions/Current": "A", "Resources": "Versions/Current/Resources",
            "Versions/Z": "Current/Resources",
        ]
        for (path, target) in links { try PosixFile.makeLink(at: scratch.url.path + "/App/" + path, to: target) }
        for format in [ArchiveFormat.zip, .sevenZip, .tarGzip, .rar] {
            let archive = try await pack(
                [scratch.url.appendingPathComponent("App")], name: "links",
                options: .init(format: format, audience: .macOnly))
            let result = try await unpack(archive.files[0], into: try scratch.folder("out-\(format)"))
            #expect(result.removedLinks == 0)
            for (path, target) in links {
                #expect(PosixFile.linkTarget(scratch.url.path + "/out-\(format)/App/" + path) == target, "\(format)")
            }
        }
    }

    @Test(arguments: [
        ("наружу", "../../../../etc"), ("рядом с архивом", "../soseda.txt"), ("абсолютная", "/etc/hosts"),
        ("через папку", "папка/../../out"),
    ])
    func linksLeadingOutsideAreRemoved(_ name: String, _ target: String) async throws {
        try scratch.write("Links/ok.txt")
        _ = try scratch.folder("Links/папка")
        try PosixFile.makeLink(at: scratch.url.path + "/Links/" + name, to: target)
        let archive = try await pack(
            [scratch.url.appendingPathComponent("Links")], options: .init(format: .sevenZip, audience: .macOnly))
        let result = try await unpack(archive.files[0], into: try scratch.folder("out"))
        #expect(result.removedLinks == 1)
        #expect(scratch.names("out/Links") == ["ok.txt", "папка"])
    }

    @Test func linkUnpackedAloneIsRemoved() async throws {
        try scratch.write("Links/a/ok.txt")
        try PosixFile.makeLink(at: scratch.url.path + "/Links/link", to: "a/ok.txt")
        let archive = try await pack(
            [scratch.url.appendingPathComponent("Links")], options: .init(format: .zip, audience: .macOnly))
        await #expect(throws: ArchiveError.nothingToPack) {
            try await unpack(archive.files[0], selection: ["Links/link"], into: try scratch.folder("out"))
        }
        #expect(scratch.names("out").isEmpty)
    }

    /// Links that are harmless by their text but climb out through each other.
    @Test func chainOfLinksCannotClimbOut() throws {
        let root = try scratch.folder("root").path
        try scratch.write("root/t/ok.txt")
        try scratch.write("root/a/b/c/ok.txt")
        try PosixFile.makeLink(at: root + "/a/b/c/up", to: "../../../t")
        try PosixFile.makeLink(at: root + "/out", to: "a/b/c/up/../../../../etc")
        try PosixFile.makeLink(at: root + "/loop", to: "loop")
        var tree = UnpackedTree(root, quarantine: nil)
        try tree.secure()
        #expect(tree.removedLinks == 2)
        #expect(PosixFile.linkTarget(root + "/a/b/c/up") == "../../../t")
        #expect(scratch.names("root") == ["a", "t"])
    }

    @Test func permissionsAreMadeSafe() throws {
        let file = try scratch.write("root/closed/run.sh")
        chmod(file.path, 0o4755)
        chmod(scratch.url.path + "/root/closed", 0o111)
        var tree = UnpackedTree(scratch.url.path + "/root", quarantine: nil)
        try tree.secure()
        #expect(try #require(PosixFile.info(file.path, followingLinks: false)).mode & 0o7777 == 0o755)
        let folder = try #require(PosixFile.info(scratch.url.path + "/root/closed", followingLinks: false))
        #expect(folder.mode & 0o7777 == 0o711)
    }

    #if canImport(Darwin)
        /// A script nobody may write to refuses new attributes. Unmarked, it
        /// would run without a question from Gatekeeper.
        @Test func readOnlyFilesKeepTheDownloadMark() async throws {
            let script = try scratch.write("Files/run.command", "#!/bin/sh")
            try scratch.write("Files/note.txt")
            chmod(script.path, 0o555)
            let archive = try await pack(
                [scratch.url.appendingPathComponent("Files")], options: .init(format: .tarGzip, audience: .macOnly))
            let mark = Array("0083;00000000;Safari;".utf8)
            #expect(setxattr(archive.files[0].path, "com.apple.quarantine", mark, mark.count, 0, 0) == 0)
            _ = try await unpack(archive.files[0], into: try scratch.folder("out"))
            for name in ["", "/run.command", "/note.txt"] {
                let path = scratch.url.path + "/out/Files" + name
                #expect(getxattr(path, "com.apple.quarantine", nil, 0, 0, 0) > 0, "\(name)")
            }
            let mode = try #require(PosixFile.info(scratch.url.path + "/out/Files/run.command", followingLinks: false))
            #expect(mode.mode & 0o777 == 0o555)
        }
    #endif

    @Test func movingNeverReplaces() throws {
        let first = try scratch.write("first.txt", "новый")
        try scratch.write("second.txt", "старый")
        #expect(try !PosixFile.move(first.path, to: scratch.url.path + "/second.txt"))
        #expect(scratch.read("second.txt") == "старый")
    }

    @Test func linksOutOfTheFolderAreNotFollowed() throws {
        let secret = try scratch.write("secret.txt", "ключ")
        try scratch.write("Project/ok.txt")
        try PosixFile.makeLink(at: scratch.url.path + "/Project/note.txt", to: "../secret.txt")
        try PosixFile.makeLink(at: scratch.url.path + "/Project/copy.txt", to: "ok.txt")
        try PosixFile.makeLink(at: scratch.url.path + "/shortcut.txt", to: secret.path)
        let project = scratch.url.appendingPathComponent("Project")
        let plan = try PackingPlanner.plan(for: [project], audience: .everyone)
        #expect(plan.items.map(\.path) == ["Project", "Project/copy.txt", "Project/ok.txt"])
        #expect(plan.skippedLinks == [project.path + "/note.txt"])
        // Chosen by hand, a link means the file behind it.
        let chosen = try PackingPlanner.plan(for: [scratch.url.appendingPathComponent("shortcut.txt")])
        #expect(chosen.fileCount == 1)
    }

    @Test func reportsNotAnArchive() async throws {
        let file = try scratch.write("fake.zip", "это не архив")
        await #expect(throws: ArchiveError.notAnArchive) { try await ArchiveReader(toolbox: toolbox).read(file) }
    }

    @Test func damagedFileDoesNotSpoilTheRest() async throws {
        var zip = ZipFixture()
        zip.add("good.txt", content: "целый файл")
        zip.add("bad.txt", content: "BROKEN-MARKER")
        var data = zip.data
        let range = try #require(data.range(of: Data("BROKEN-MARKER".utf8)))
        data[range.lowerBound] = 0x58
        let archive = scratch.url.appendingPathComponent("damaged.zip")
        try data.write(to: archive)
        let result = try await unpack(archive, into: try scratch.folder("out"))
        #expect(result.damaged == ["bad.txt"])
        #expect(scratch.read("out/damaged/good.txt") == "целый файл")
    }

    @Test(.enabled(if: getuid() != 0)) func lockedFileIsSkipped() async throws {
        try scratch.write("П/открытый.txt")
        try scratch.write("П/закрытый.txt")
        chmod(scratch.url.path + "/П/закрытый.txt", 0)
        let source = scratch.url.appendingPathComponent("П")
        let plan = try PackingPlanner.plan(for: [source], audience: .everyone)
        #expect(plan.unreadable.count == 1)
        #expect(try await pack([source]).fileCount == 1)
    }

    // MARK: Cleanliness

    @Test func cancellationLeavesNothing() async throws {
        let source = scratch.url.appendingPathComponent("big.bin")
        try Data(count: 400_000_000).write(to: source)
        let toolbox = toolbox
        let folder = scratch.url
        let task = Task {
            let plan = try PackingPlanner.plan(for: [source], audience: .everyone)
            return try await Packer(toolbox: toolbox).pack(
                plan, sources: [source], name: "x", into: folder, options: .init(format: .sevenZip, level: .maximum))
        }
        try await Task.sleep(for: .milliseconds(400))
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(scratch.names() == ["big.bin"])
    }

    @Test func nothingIsLeftBehind() async throws {
        let archive = try await pack([try scratch.write("a.txt")])
        _ = try await unpack(archive.files[0], into: try scratch.folder("out"))
        #expect(scratch.names() == ["a.txt", "out", "Архив.zip"].sorted())
    }

    @Test func reportsProgress() async throws {
        let source = scratch.url.appendingPathComponent("big.bin")
        try Data(count: 50_000_000).write(to: source)
        let seen = Seen()
        let plan = try PackingPlanner.plan(for: [source], audience: .everyone)
        _ = try await Packer(toolbox: toolbox).pack(
            plan, sources: [source], name: "x", into: scratch.url, options: .init()
        ) { phase, progress in seen.add(phase, progress) }
        #expect(seen.phases == [.preparing, .packing, .checking])
        #expect(seen.largestFraction > 0)
    }
}

private final class Seen: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [WorkPhase] = []
    private var maximum = 0.0

    func add(_ phase: WorkPhase, _ progress: EngineProgress) {
        lock.withLock {
            if storage.last != phase { storage.append(phase) }
            maximum = max(maximum, progress.fraction ?? 0)
        }
    }

    var phases: [WorkPhase] { lock.withLock { storage } }
    var largestFraction: Double { lock.withLock { maximum } }
}

@Suite struct ArchiveNamingTests {
    @Test(arguments: [
        ("Отчёт.zip", "Отчёт"), ("a.tar.gz", "a"), ("a.tgz", "a"), ("b.part01.rar", "b"), ("c.zip.001", "c"),
        ("v1.2.zip", "v1.2"), ("d.7z.002", "d"), ("photo.r00", "photo"),
    ])
    func baseNames(_ file: String, _ expected: String) {
        #expect(ArchiveNaming.baseName(of: URL(fileURLWithPath: "/x/" + file)) == expected)
    }

    @Test func recognizesArchives() {
        for name in ["a.zip", "a.RAR", "a.7z.001", "a.tar.gz", "a.r05", "a.z01"] {
            #expect(ArchiveNaming.isArchive(URL(fileURLWithPath: "/x/" + name)), "\(name)")
        }
        for name in ["a.docx", "a.app", "photo.jpg", "report.001"] {
            #expect(!ArchiveNaming.isArchive(URL(fileURLWithPath: "/x/" + name)), "\(name)")
        }
    }

    @Test func findsFirstPartWithOrWithoutZeros() throws {
        let scratch = try Scratch()
        let last = try scratch.write("b.part10.rar")
        let plain = try scratch.write("b.part1.rar")
        #expect(ArchiveNaming.firstVolume(of: last) == plain)
        let padded = try scratch.write("b.part01.rar")
        #expect(ArchiveNaming.firstVolume(of: last) == padded)
    }

    @Test func dropsNestedSelection() {
        #expect(Extractor.withoutNested(["a/b", "a", "ab/c", "a/b/c"]) == ["a", "ab/c"])
    }
}
