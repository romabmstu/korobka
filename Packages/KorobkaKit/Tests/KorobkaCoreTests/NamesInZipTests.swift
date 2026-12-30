import Foundation
import TestSupport
import Testing

@testable import KorobkaCore

@Suite struct CodePageTests {
    @Test func decodesCyrillic() {
        #expect(CodePage.dosCyrillic.decode(LegacyName.cp866) == LegacyName.text)
        #expect(CodePage.windowsCyrillic.decode(LegacyName.cp1251) == LegacyName.text)
    }

    @Test func tablesCoverEveryByte() {
        for page in [CodePage.dosCyrillic, .windowsCyrillic] {
            #expect(page.decode(UInt8.min...UInt8.max)?.unicodeScalars.count == 256)
        }
    }

    @Test func detectsEncoding() {
        #expect(CodePage.detect([Data(LegacyName.cp866)], fallback: .dosUS) == .dosCyrillic)
        #expect(CodePage.detect([Data(LegacyName.cp1251)], fallback: .dosUS) == .windowsCyrillic)
        #expect(CodePage.detect([Data(LegacyName.text.utf8)], fallback: .dosUS) == .utf8)
        #expect(CodePage.detect([Data("plain.txt".utf8)], fallback: .dosUS) == .utf8)
    }

    @Test(arguments: ["ДОГОВОР", "Смета", "ПРИЛОЖЕНИЕ 1.PDF", "фото с дачи.jpg", "Акт №5.doc"])
    func detectsShortNames(_ name: String) throws {
        let bytes = try #require(Self.encodeCP866(name))
        #expect(CodePage.detect([Data(bytes)], fallback: .dosUS) == .dosCyrillic)
    }

    @Test func fallsBackWhenNothingFits() {
        // "日本語" in Shift-JIS.
        let name = Data([0x93, 0xFA, 0x96, 0x7B, 0x8C, 0xEA])
        #expect(CodePage.detect([name], fallback: .shiftJIS) == .shiftJIS)
    }

    private static func encodeCP866(_ text: String) -> [UInt8]? {
        let table = Array((CodePage.dosCyrillic.decode(UInt8.min...UInt8.max) ?? "").unicodeScalars)
        let bytes = text.unicodeScalars.compactMap { table.firstIndex(of: $0) }.map(UInt8.init)
        return bytes.count == text.unicodeScalars.count ? bytes : nil
    }
}

@Suite struct ZipReportTests {
    @Test func reportsWhatFinderProduces() throws {
        var zip = ZipFixture()
        zip.add("Отчёт й.txt".decomposedStringWithCanonicalMapping)
        zip.add("__MACOSX/._x")
        let report = try #require(ZipReport(zip.data))
        #expect(report.entryCount == 2)
        #expect(report.unmarkedNamesAreUTF8)
        #expect(report.problems == [.unmarkedNames, .decomposedNames, .macJunk])
    }

    @Test func acceptsProperArchives() throws {
        var zip = ZipFixture()
        zip.add("Отчёт.txt", utf8Flag: true)
        zip.add("folder/readme.md")
        #expect(try #require(ZipReport(zip.data)).problems.isEmpty)
    }

    @Test func windowsArchiveIsNotAProblem() throws {
        var zip = ZipFixture()
        zip.add(LegacyName.cp866)
        let report = try #require(ZipReport(zip.data))
        #expect(report.unmarkedNames.count == 1)
        #expect(!report.unmarkedNamesAreUTF8)
        #expect(report.problems.isEmpty)
    }

    @Test func seesForbiddenNames() throws {
        var zip = ZipFixture()
        zip.add("12:30.txt")
        #expect(try #require(ZipReport(zip.data)).problems == [.forbiddenNames])
    }

    @Test func survivesGarbage() {
        #expect(ZipReport(Data()) == nil)
        #expect(ZipReport(Data(repeating: 0x50, count: 100)) == nil)

        var zip = ZipFixture()
        zip.add("a.txt")
        zip.add("b.txt")
        let good = zip.data
        // Cut and corrupt at every position: any answer is fine, a crash is not.
        for length in 0..<good.count { _ = ZipReport(good.prefix(length)) }
        for index in good.indices {
            var broken = good
            broken[index] = 0xFF
            _ = ZipReport(broken)
        }
    }
}
