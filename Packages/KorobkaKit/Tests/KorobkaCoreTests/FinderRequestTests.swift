import Foundation
import Testing

@testable import KorobkaCore

@Suite struct FinderRequestTests {
    private let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("korobka-finder-\(UUID().uuidString)")

    @Test func commandArrivesOnce() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let request = FinderRequest(.zip, paths: ["/tmp/Отчёт за июль", "/tmp/a&b?c=d.txt"])
        let link = try request.save(in: folder)
        #expect(!link.absoluteString.contains("tmp"))
        #expect(FinderRequest.take(link, from: folder) == request)
        #expect(FinderRequest.take(link, from: folder) == nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    @Test(arguments: [
        "korobka://finder/11111111-2222-3333-4444-555555555555", "korobka://finder/../secret", "korobka://finder",
        "korobka://other/11111111-2222-3333-4444-555555555555", "https://finder/11111111-2222-3333-4444-555555555555",
        "korobka://finder/secret", "korobka://finder/x/11111111-2222-3333-4444-555555555555",
    ])
    func foreignLinksDoNothing(_ link: String) throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        _ = try FinderRequest(.zip, paths: ["/tmp/x"]).save(in: folder)
        try Data(#"{"command":"zip","paths":["/tmp/x"]}"#.utf8).write(to: folder.appendingPathComponent("secret.json"))
        #expect(FinderRequest.take(try #require(URL(string: link)), from: folder) == nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 2)
    }

    @Test func menuFollowsTheSelection() {
        #expect(FinderRequest.commands(for: ["a.zip", "b.part1.rar", "c.7z.001"]) == [.unpack, .open])
        #expect(FinderRequest.commands(for: ["a.zip", "photo.jpg"]) == [.zip, .newArchive])
        #expect(FinderRequest.commands(for: ["Новая папка"]) == [.zip, .newArchive])
        #expect(FinderRequest.commands(for: []).isEmpty)
    }
}
