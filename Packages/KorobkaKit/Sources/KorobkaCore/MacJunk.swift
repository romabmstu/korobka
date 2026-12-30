import Foundation

/// Service files macOS leaves around. They mean nothing on Windows and only
/// confuse whoever unpacks the archive.
public enum MacJunk {
    private static let names: Set<String> = [
        ".DS_Store", ".localized", ".Spotlight-V100", ".Trashes", ".fseventsd", ".TemporaryItems",
        ".DocumentRevisions-V100", ".AppleDouble", ".AppleDB", ".AppleDesktop", ".apdisk", ".VolumeIcon.icns",
        "__MACOSX", "Icon\r",
    ]

    /// First bytes of an AppleDouble file ("._name").
    public static let appleDoubleSignature: [UInt8] = [0x00, 0x05, 0x16, 0x07]

    public static func isJunk(name: String) -> Bool {
        names.contains(name)
    }

    /// Names like `._photo.jpg` usually hold a resource fork, but a file may
    /// legitimately be called that. Check the signature when the file is at hand.
    public static func looksLikeAppleDouble(name: String) -> Bool {
        name.hasPrefix("._") && name.count > 2
    }

    /// For paths inside an archive, where only the name is known.
    public static func isJunk(archivePath path: String) -> Bool {
        path.split(separator: "/").contains { isJunk(name: String($0)) || looksLikeAppleDouble(name: String($0)) }
    }
}
