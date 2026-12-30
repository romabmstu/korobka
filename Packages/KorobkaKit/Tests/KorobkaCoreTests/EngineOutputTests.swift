import Foundation
import Testing

@testable import KorobkaCore

@Suite struct ProgressParserTests {
    @Test func readsRedrawnLine() {
        var parser = ProgressParser()
        let first = parser.consume(Data("  0%\u{8}\u{8}\u{8}\u{8} 47% 12 + Отчёты/июль - итог.docx".utf8))
        #expect(first == EngineProgress(fraction: 0.47, currentFile: "Отчёты/июль - итог.docx"))
    }

    @Test func survivesSplitChunks() {
        var parser = ProgressParser()
        let bytes = Data(" 63% 5 - Папка/файл.txt\u{8}".utf8)
        var last: EngineProgress?
        for byte in bytes { last = parser.consume(Data([byte])) ?? last }
        #expect(last?.fraction == 0.63)
        #expect(last?.currentFile == "Папка/файл.txt")
    }

    @Test func ignoresEverythingElse() {
        var parser = ProgressParser()
        #expect(parser.consume(Data("Creating archive: 100% cotton.zip\n".utf8)) == nil)
        #expect(parser.consume(Data("Everything is Ok\n 999%\n".utf8)) == nil)
    }
}

@Suite struct ListingParserTests {
    static let sevenZip = """
        7-Zip (z) 26.07 (x64) : Copyright (c) 1999-2026 Igor Pavlov : 2026-12-29

        Listing archive: ../out.7z

        --
        Path = ../out.7z
        Type = 7z
        Physical Size = 302
        Method = LZMA2:12 7zAES
        Solid = +

        ----------
        Path = Папка
        Size = 0
        Modified = 2026-12-30 13:12:52.2666033
        Attributes = D drwxr-xr-x
        Encrypted = -

        Path = Папка/a = b.txt
        Size = 12
        Packed Size =
        Modified = 2026-12-30 13:12:52.2665615
        Attributes = A -rw-r--r--
        Encrypted = +
        Method = LZMA2:12 7zAES:19

        """

    @Test func readsEntries() throws {
        let listing = ListingParser.parse(Self.sevenZip)
        #expect(listing.type == "7z")
        #expect(listing.method == "LZMA2:12 7zAES")
        #expect(listing.entries.map(\.path) == ["Папка", "Папка/a = b.txt"])
        #expect(listing.entries.map(\.isDirectory) == [true, false])
        #expect(listing.entries.map(\.isEncrypted) == [false, true])
        #expect(listing.entries[1].size == 12)
        let date = try #require(listing.entries[1].modified)
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .minute], from: date)
        #expect(parts.year == 2026 && parts.minute == 12)
    }

    @Test func emptyArchive() {
        #expect(ListingParser.parse("--\nType = zip\n\n----------\n").entries.isEmpty)
    }
}

@Suite struct ArchiveTreeTests {
    @Test func buildsMissingFolders() {
        let tree = ArchiveNode.tree(from: [
            ArchiveEntry(path: "b.txt", isDirectory: false, size: 1),
            ArchiveEntry(path: "Папка/Внутри/a.txt", isDirectory: false, size: 5),
            ArchiveEntry(path: "Папка/c.txt", isDirectory: false, size: 7),
            ArchiveEntry(path: "Пусто", isDirectory: true, size: 0),
        ])
        #expect(tree.map(\.name) == ["Папка", "Пусто", "b.txt"])
        #expect(tree[0].size == 12)
        #expect(tree[0].children?.map(\.name) == ["Внутри", "c.txt"])
        #expect(tree[0].children?[0].children?.first?.id == "Папка/Внутри/a.txt")
        #expect(tree[1].children?.isEmpty == true)
        #expect(tree[2].children == nil)
    }

    @Test func hostileNestingDoesNotOverflow() {
        let path = String(repeating: "a/", count: 30_000) + "end"
        #expect(ArchiveNode.tree(from: [ArchiveEntry(path: path, isDirectory: false, size: 1)]).count == 1)
    }
}

@Suite struct DiagnosisTests {
    @Test func explainsFailures() {
        func error(_ output: String) -> ArchiveError { EngineDiagnosis.error(status: 2, output: output) }
        #expect(error("ERROR: Wrong password : a.txt") == .wrongPassword)
        #expect(error("ERROR: a.7z : Cannot open encrypted archive. Wrong password?") == .wrongPassword)
        #expect(error("\nEnter password:\n\nBreak signaled") == .passwordRequired)
        #expect(error("ERROR: a.txt : Cannot open the file as archive") == .notAnArchive)
        #expect(error("ERROR: CRC Failed : a.txt") == .damaged)
        #expect(error("ERROR = Missing volume : a.7z.002\n") == .missingVolume("a.7z.002"))
    }

    @Test func listsDamagedFiles() {
        let output = "ERROR: CRC Failed : Папка/a.txt\nEverything else\nERROR: Data Error : b.txt"
        #expect(EngineDiagnosis.skippedFiles(in: output) == ["Папка/a.txt", "b.txt"])
    }
}

@Suite struct PasswordTests {
    @Test func generatesDistinctUsablePasswords() {
        let passwords = Set((0..<200).map { _ in PasswordGenerator.make() })
        #expect(passwords.count == 200)
        for password in passwords {
            #expect(password.count == 23)
            #expect(PasswordCheck.check(password, for: .zip) == .fine)
        }
    }

    @Test func zipNeedsLatinPasswords() {
        #expect(PasswordCheck.check("секретный пароль", for: .zip) == .notASCII)
        #expect(PasswordCheck.check("секретный пароль", for: .sevenZip) == .fine)
        #expect(PasswordCheck.check("abc", for: .zip) == .short)
        #expect(PasswordCheck.check("abc\ndefghij", for: .sevenZip) == .containsLineBreak)
    }
}

@Suite struct EngineCommandTests {
    @Test func passwordStaysOffTheCommandLine() {
        let secret = "Very-Secret-42"
        for format in ArchiveFormat.allCases {
            let options = PackingOptions(format: format, password: secret)
            let commands = [
                EngineCommand.pack(to: "/tmp/a", inputs: ["."], options: options),
                EngineCommand.rarPack(to: "/tmp/a", inputs: ["."], options: options),
                EngineCommand.tarStream(inputs: ["."], options: options),
            ]
            #expect(!commands.joined().contains { $0.contains(secret) })
        }
    }

    @Test func hidesNamesOnlyWhereTheFormatCan() {
        let zip = EngineCommand.pack(to: "a", inputs: ["."], options: .init(format: .zip, password: "x"))
        let sevenZip = EngineCommand.pack(to: "a", inputs: ["."], options: .init(format: .sevenZip, password: "x"))
        #expect(!zip.contains("-mhe=on") && zip.contains("-mem=AES256"))
        #expect(sevenZip.contains("-mhe=on"))
    }
}
