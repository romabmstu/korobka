import Foundation
import Testing

@testable import KorobkaCore

@Suite struct WindowsNamesTests {
    @Test(arguments: [
        ("Отчёт.docx", "Отчёт.docx"),
        ("Кто виноват?.txt", "Кто виноват_.txt"),
        ("12:30 встреча.txt", "12-30 встреча.txt"),
        ("«План» <черновик>.txt", "«План» (черновик).txt"),
        ("a\"b\"|c*.txt", "a'b'-c_.txt"),
        ("back\\slash", "back-slash"),
        ("tab\there", "tab_here"),
        ("Конец. ", "Конец"),
        ("...", "_"),
        ("aux", "_aux"),
        ("NUL.txt", "_NUL.txt"),
        ("com1.log", "_com1.log"),
        ("console.log", "console.log"),
        (".gitignore", ".gitignore"),
    ])
    func fixes(_ input: String, _ expected: String) {
        #expect(Array(WindowsNames.fixed(input).utf8) == Array(expected.utf8))
    }

    @Test func composesLetters() {
        let decomposed = "Йод и ёлка".decomposedStringWithCanonicalMapping
        #expect(WindowsNames.issues(in: decomposed) == [.decomposed])
        #expect(Array(WindowsNames.fixed(decomposed).utf8) == Array("Йод и ёлка".utf8))
    }

    @Test func leavesGoodNamesAlone() {
        for name in ["Отчёт за июль.docx", "photo.jpg", ".env", "日本語.txt", "🎁 подарок.png", "a.b.c"] {
            #expect(WindowsNames.issues(in: name).isEmpty)
            #expect(Array(WindowsNames.fixed(name).utf8) == Array(name.utf8))
        }
    }

    @Test func shortensButKeepsExtension() {
        let long = String(repeating: "ы", count: 300) + ".docx"
        let fixed = WindowsNames.fixed(long)
        #expect(fixed.utf16.count == 255)
        #expect(fixed.hasSuffix(".docx"))
        #expect(WindowsNames.numbered(fixed, 12).utf16.count <= 255)
    }

    @Test func numbersBeforeExtension() {
        #expect(WindowsNames.numbered("Отчёт.docx", 2) == "Отчёт (2).docx")
        #expect(WindowsNames.numbered("Папка", 3) == "Папка (3)")
        #expect(WindowsNames.numbered(".env", 2) == ".env (2)")
    }

    @Test func fixedNamesAreAlwaysClean() {
        for name in ["con.", "NUL ", "?.", "aux.txt.", " . ", "\u{7F}", "prn:"] {
            #expect(WindowsNames.issues(in: WindowsNames.fixed(name)).isEmpty, "\(name)")
        }
    }
}

@Suite struct MacJunkTests {
    @Test func recognizesServiceFiles() {
        #expect(MacJunk.isJunk(archivePath: "__MACOSX/Папка/._файл.txt"))
        #expect(MacJunk.isJunk(archivePath: "Папка/.DS_Store"))
        #expect(!MacJunk.isJunk(archivePath: "Папка/.gitignore"))
        #expect(!MacJunk.isJunk(archivePath: "DS_Store.txt"))
    }
}
