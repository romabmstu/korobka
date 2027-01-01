import CryptoKit
import Foundation
import KorobkaCore
import Testing

@Suite struct UpdateTests {
    private let key = Curve25519.Signing.PrivateKey()
    private let archive = Data("Korobka.zip".utf8)

    private var publicKey: String { key.publicKey.rawRepresentation.base64EncodedString() }

    private func update(build: Int = 50, minimumSystem: String = "14.0") -> Update {
        Update(version: "0.2.0", build: build, minimumSystem: minimumSystem, archive: archive)
    }

    @Test func signedDescriptionIsReadBack() throws {
        let read = try Update(signedFile: update().signedFile(with: key), publicKey: publicKey)
        #expect(read == update())
        #expect(read.describes(archive))
        #expect(!read.describes(Data("Korobka.zap".utf8)))
    }

    @Test func otherKeysAreRefused() throws {
        let file = try update().signedFile(with: Curve25519.Signing.PrivateKey())
        #expect(throws: Update.Failure.badSignature) { try Update(signedFile: file, publicKey: publicKey) }
    }

    @Test func changedDescriptionIsRefused() throws {
        let file = try JSONSerialization.jsonObject(with: update().signedFile(with: key)) as? [String: String]
        var changed = try #require(file)
        let other = try JSONEncoder().encode(update(build: 99))
        changed["payload"] = other.base64EncodedString()
        let data = try JSONSerialization.data(withJSONObject: changed)
        #expect(throws: Update.Failure.badSignature) { try Update(signedFile: data, publicKey: publicKey) }
    }

    @Test(arguments: ["", "{}", "<html>", #"{"payload":"","signature":""}"#])
    func otherAnswersAreRefused(_ text: String) {
        #expect(throws: Update.Failure.self) { try Update(signedFile: Data(text.utf8), publicKey: publicKey) }
        #expect(throws: Update.Failure.unreadable) { try Update(signedFile: Data(text.utf8), publicKey: "") }
    }

    @Test func onlyLaterBuildsForThisSystemAreNewer() {
        let sonoma = OperatingSystemVersion(majorVersion: 14, minorVersion: 2, patchVersion: 0)
        #expect(update().isNewer(than: 49, on: sonoma))
        #expect(!update().isNewer(than: 50, on: sonoma))
        #expect(!update().isNewer(than: 51, on: sonoma))
        #expect(update(minimumSystem: "14.2").isNewer(than: 1, on: sonoma))
        #expect(!update(minimumSystem: "14.3").isNewer(than: 1, on: sonoma))
        #expect(!update(minimumSystem: "15").isNewer(than: 1, on: sonoma))
        #expect(!update(minimumSystem: "").isNewer(than: 1, on: sonoma))
    }
}
