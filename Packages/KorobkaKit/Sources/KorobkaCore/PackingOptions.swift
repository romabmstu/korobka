import Foundation

public enum ArchiveFormat: String, Sendable, CaseIterable, Codable, Identifiable {
    case zip, sevenZip, rar, tarGzip

    public var id: String { rawValue }

    public var fileExtension: String {
        switch self {
        case .zip: "zip"
        case .sevenZip: "7z"
        case .tarGzip: "tar.gz"
        case .rar: "rar"
        }
    }

    public var supportsPassword: Bool { self != .tarGzip }
    public var canHideNames: Bool { self == .sevenZip || self == .rar }
    public var supportsVolumes: Bool { self != .tarGzip }
}

public enum CompressionLevel: String, Sendable, CaseIterable, Codable, Identifiable {
    case fast, normal, maximum

    public var id: String { rawValue }
}

public enum ZipProtection: String, Sendable, CaseIterable, Codable, Identifiable {
    /// WinZip AES. Not supported by Windows Explorer.
    case aes256
    /// PKZIP encryption. Supported by Explorer, but weak.
    case zipCrypto

    public var id: String { rawValue }
}

public enum VolumeSize: Int64, Sendable, CaseIterable, Codable, Identifiable {
    /// Base64 adds a third, so this fits a 25 MB limit.
    case mail = 18_000_000
    case hundredMegabytes = 100_000_000
    case messenger = 1_900_000_000
    case fat32 = 4_000_000_000

    public var id: Int64 { rawValue }
}

public enum Audience: String, Sendable, CaseIterable, Codable, Identifiable {
    /// Names adjusted for Windows, links replaced with files.
    case everyone
    /// Names and links as they are.
    case macOnly

    public var id: String { rawValue }
}

public struct PackingOptions: Sendable, Equatable {
    public var format: ArchiveFormat
    public var level: CompressionLevel
    public var password: String?
    public var zipProtection: ZipProtection
    public var hidesNames: Bool
    public var volumeSize: VolumeSize?
    public var audience: Audience

    public init(
        format: ArchiveFormat = .zip,
        level: CompressionLevel = .normal,
        password: String? = nil,
        zipProtection: ZipProtection = .aes256,
        hidesNames: Bool = true,
        volumeSize: VolumeSize? = nil,
        audience: Audience = .everyone
    ) {
        self.format = format
        self.level = level
        self.password = password
        self.zipProtection = zipProtection
        self.hidesNames = hidesNames
        self.volumeSize = volumeSize
        self.audience = audience
    }

    /// Composed (NFC), as typed on a keyboard; pasted text may be decomposed.
    public var effectivePassword: String? {
        guard format.supportsPassword, let password, !password.isEmpty else { return nil }
        return password.precomposedStringWithCanonicalMapping
    }

    public var effectiveVolumeSize: VolumeSize? {
        format.supportsVolumes ? volumeSize : nil
    }
}
