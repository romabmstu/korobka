import CryptoKit
import Foundation
import KorobkaCore
import Testing

@testable import KorobkaEngine

@Suite(.enabled(if: FileManager.default.isExecutableFile(atPath: "/usr/bin/ditto")))
struct UpdaterTests {
    private struct Refused: Error {}

    private let key = Curve25519.Signing.PrivateKey()
    private let scratch: Scratch
    private let current: URL

    init() throws {
        scratch = try Scratch()
        current = scratch.url.appendingPathComponent("Applications/Korobka.app")
        try makeApp("Applications", build: 10)
    }

    private func makeApp(_ folder: String, build: Int) throws {
        let info = ["CFBundleVersion": String(build)]
        let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try scratch.write("\(folder)/Korobka.app/Contents/Info.plist", String(decoding: data, as: UTF8.self))
        try scratch.write("\(folder)/Korobka.app/Contents/MacOS/\(build)")
    }

    private func release(build: Int, claiming claimed: Int? = nil) async throws -> (Update, Data) {
        let folder = "release-\(build)"
        try makeApp(folder, build: build)
        let archive = scratch.url.path + "/\(build).zip"
        let result = try await ToolRunner().run([
            .init(
                executable: URL(fileURLWithPath: "/usr/bin/ditto"),
                arguments: ["-c", "-k", "--keepParent", "\(scratch.url.path)/\(folder)/Korobka.app", archive])
        ])
        #expect(result.status == 0)
        let data = try Data(contentsOf: URL(fileURLWithPath: archive))
        return (Update(version: "0.2.0", build: claimed ?? build, minimumSystem: "14.0", archive: data), data)
    }

    private func updater(
        _ update: Update, _ archive: Data, checkSignature: @escaping @Sendable (URL) throws -> Void = { _ in }
    ) throws -> Updater {
        let description = try update.signedFile(with: key)
        return Updater(
            publicKey: key.publicKey.rawRepresentation.base64EncodedString(),
            fetch: { url in
                switch url.absoluteString {
                case "https://github.com/romabmstu/korobka/releases/latest/download/update.json": description
                case "https://github.com/romabmstu/korobka/releases/download/v0.2.0/Korobka.zip": archive
                default: throw URLError(.fileDoesNotExist)
                }
            }, checkSignature: checkSignature)
    }

    private func files(in app: URL) -> [String]? {
        try? FileManager.default.contentsOfDirectory(atPath: app.path + "/Contents/MacOS")
    }

    @Test func replacesTheApp() async throws {
        let (update, archive) = try await release(build: 11)
        let updater = try updater(update, archive)
        let latest = try await updater.latest()
        #expect(latest == update)

        let app = try await updater.prepare(latest, for: current)
        #expect(files(in: current) == ["10"])
        #expect(Updater.canReplace(current))
        try Updater.install(app, over: current)
        #expect(files(in: current) == ["11"])
        #expect(!PosixFile.exists(app.deletingLastPathComponent().path))
    }

    @Test func otherArchivesAreRefused() async throws {
        let (update, archive) = try await release(build: 11)
        let updater = try updater(update, archive + [0])
        await #expect(throws: Updater.Failure.wrongArchive) { try await updater.prepare(update, for: current) }
    }

    /// Would be offered again after every restart.
    @Test func anAppWithAnotherBuildNumberIsRefused() async throws {
        let (update, archive) = try await release(build: 11, claiming: 12)
        let updater = try updater(update, archive)
        await #expect(throws: Updater.Failure.wrongApp) { try await updater.prepare(update, for: current) }
    }

    @Test func anotherDeveloperIsRefused() async throws {
        let (update, archive) = try await release(build: 11)
        let updater = try updater(update, archive) { _ in throw Refused() }
        await #expect(throws: Refused.self) { try await updater.prepare(update, for: current) }
        #expect(files(in: current) == ["10"])
    }

    @Test(.enabled(if: getuid() != 0))
    func aReadOnlyCopyIsLeftAlone() throws {
        let folder = current.deletingLastPathComponent().path
        chmod(folder, 0o500)
        defer { chmod(folder, 0o700) }
        #expect(!Updater.canReplace(current))
    }
}
