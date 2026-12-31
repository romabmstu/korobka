import Foundation

/// Recognizes archives by name alone, without opening them.
public enum ArchiveFileName {
    public static let extensions: Set<String> = [
        "zip", "zipx", "7z", "rar", "tar", "gz", "tgz", "bz2", "tbz", "tbz2", "xz", "txz", "zst", "tzst", "lzma",
        "cab", "iso", "wim", "arj", "lzh", "lha", "cpio", "deb", "rpm", "xar", "z",
    ]

    public static func isArchive(_ name: String) -> Bool {
        extensions.contains((name as NSString).pathExtension.lowercased()) || isPart(name)
    }

    /// One of the files of a split archive: `Report.zip.002`, `Report.r01`.
    public static func isPart(_ name: String) -> Bool {
        name.range(
            of: #"\.(zip|7z|rar|tar|gz)\.\d{3}$|\.[rz]\d{2}$"#, options: [.regularExpression, .caseInsensitive]) != nil
    }
}
