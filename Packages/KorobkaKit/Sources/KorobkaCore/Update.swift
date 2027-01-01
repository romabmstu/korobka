import CryptoKit
import Foundation

/// A release, as its signed `update.json` describes it.
public struct Update: Codable, Equatable, Sendable {
    public enum Failure: Error, Equatable {
        case badSignature
        case unreadable
    }

    public let version: String
    /// The number of commits, so a later build always has a greater one.
    public let build: Int
    public let minimumSystem: String
    public let size: Int
    public let sha256: String

    public init(version: String, build: Int, minimumSystem: String, archive: Data) {
        self.version = version
        self.build = build
        self.minimumSystem = minimumSystem
        size = archive.count
        sha256 = Self.digest(archive)
    }

    public func describes(_ archive: Data) -> Bool {
        archive.count == size && Self.digest(archive) == sha256
    }

    public func isNewer(than build: Int, on system: OperatingSystemVersion) -> Bool {
        let parts = minimumSystem.split(separator: ".").compactMap { Int($0) }
        guard self.build > build, let major = parts.first else { return false }
        let minor = parts.count > 1 ? parts[1] : 0
        return (system.majorVersion, system.minorVersion) >= (major, minor)
    }

    private static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - Signature

extension Update {
    /// The description travels as the exact bytes that were signed.
    private struct Envelope: Codable {
        let payload: Data
        let signature: Data
    }

    public init(signedFile: Data, publicKey: String) throws(Failure) {
        guard let envelope = try? JSONDecoder().decode(Envelope.self, from: signedFile),
            let key = Data(base64Encoded: publicKey).flatMap({
                try? Curve25519.Signing.PublicKey(rawRepresentation: $0)
            })
        else { throw .unreadable }
        guard key.isValidSignature(envelope.signature, for: envelope.payload) else { throw .badSignature }
        guard let update = try? JSONDecoder().decode(Update.self, from: envelope.payload) else { throw .unreadable }
        self = update
    }

    public func signedFile(with key: Curve25519.Signing.PrivateKey) throws -> Data {
        let payload = try JSONEncoder().encode(self)
        return try JSONEncoder().encode(Envelope(payload: payload, signature: key.signature(for: payload)))
    }
}
