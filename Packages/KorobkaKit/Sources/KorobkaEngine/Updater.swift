import Foundation
import KorobkaCore

/// Replaces the app with a newer release from GitHub.
public struct Updater: Sendable {
    public typealias Fetch = @Sendable (URL) async throws -> Data

    public enum Failure: Error, Equatable {
        /// Not the file that the signed description promises.
        case wrongArchive
        case wrongApp
    }

    private static let releases = "https://github.com/romabmstu/korobka/releases"

    private let publicKey: String
    private let fetch: Fetch
    private let checkSignature: @Sendable (URL) throws -> Void

    /// - Parameter checkSignature: throws if the app was not signed by the same developer.
    public init(
        publicKey: String, fetch: @escaping Fetch, checkSignature: @escaping @Sendable (URL) throws -> Void
    ) {
        self.publicKey = publicKey
        self.fetch = fetch
        self.checkSignature = checkSignature
    }

    public func latest() async throws -> Update {
        let file = try await fetch(Self.address("latest/download/update.json"))
        return try Update(signedFile: file, publicKey: publicKey)
    }

    /// Downloads and checks a release. Returns an app ready for `install`.
    public func prepare(_ update: Update, for current: URL) async throws -> URL {
        let data = try await fetch(Self.address("download/v\(update.version)/Korobka.zip"))
        guard update.describes(data) else { throw Failure.wrongArchive }
        let folder = try FileManager.default.url(
            for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: current, create: true)
        do {
            let archive = folder.appendingPathComponent("Korobka.zip")
            try data.write(to: archive)
            let ditto = ToolRunner.Stage(
                executable: URL(fileURLWithPath: "/usr/bin/ditto"), arguments: ["-x", "-k", archive.path, folder.path])
            let app = folder.appendingPathComponent("Korobka.app", isDirectory: true)
            guard try await ToolRunner().run([ditto]).status == 0, Self.build(of: app) == update.build else {
                throw Failure.wrongApp
            }
            try checkSignature(app)
            return app
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    /// False for a copy opened from the disk image or moved to a read-only folder by Gatekeeper.
    public static func canReplace(_ app: URL) -> Bool {
        [app, app.deletingLastPathComponent()].allSatisfy { FileManager.default.isWritableFile(atPath: $0.path) }
    }

    /// The running process keeps the files that it has already opened.
    public static func install(_ app: URL, over current: URL) throws {
        _ = try FileManager.default.replaceItemAt(current, withItemAt: app, options: .usingNewMetadataOnly)
        try? FileManager.default.removeItem(at: app.deletingLastPathComponent())
    }

    private static func build(of app: URL) -> Int? {
        let info = app.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: info),
            let values = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }
        return (values["CFBundleVersion"] as? String).flatMap { Int($0) }
    }

    private static func address(_ path: String) throws -> URL {
        guard let url = URL(string: releases + "/" + path) else { throw URLError(.badURL) }
        return url
    }
}
