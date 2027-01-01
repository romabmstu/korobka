import Foundation

public enum MacJunk {
    private static let names: Set<String> = [
        ".DS_Store", ".localized", ".Spotlight-V100", ".Trashes", ".fseventsd", ".TemporaryItems",
        ".DocumentRevisions-V100", ".AppleDouble", ".AppleDB", ".AppleDesktop", ".apdisk", ".VolumeIcon.icns",
        "__MACOSX", "Icon\r",
    ]

    public static let appleDoubleSignature: [UInt8] = [0x00, 0x05, 0x16, 0x07]

    public static func isJunk(name: String) -> Bool {
        names.contains(name)
    }

    /// The name alone proves nothing; check the signature if the file is at hand.
    public static func looksLikeAppleDouble(name: String) -> Bool {
        name.hasPrefix("._") && name.count > 2
    }

    public static func isJunk(archivePath path: String) -> Bool {
        path.split(separator: "/").contains { isJunk(name: String($0)) || looksLikeAppleDouble(name: String($0)) }
    }
}
