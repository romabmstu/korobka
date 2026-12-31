import Foundation

/// Command lines for the bundled `7zz` and, when installed, RARLAB's `rar`.
///
/// A password never appears among the arguments, where `ps` would show it to
/// every process on the Mac. An empty `-p` makes the tools read it from
/// standard input instead.
public enum EngineCommand {
    /// Always answer yes, UTF-8 output, percentages on the given stream.
    private static func common(progressOn stream: Int) -> [String] {
        ["-y", "-sccUTF-8", "-scsUTF-8", "-bsp\(stream)", "-bb0"]
    }

    /// Packs the current folder (`.`) or the given absolute paths.
    ///
    /// - Parameter excluded: a file listing paths inside the archive to leave out.
    public static func pack(
        to output: String, inputs: [String], options: PackingOptions, excluded: String? = nil
    ) -> [String] {
        var arguments = ["a", options.format == .zip ? "-tzip" : "-t7z"] + common(progressOn: 1)
        arguments.append(level(options.level))
        if options.format == .zip {
            // Marks every non-ASCII name as UTF-8.
            arguments.append("-mcu=on")
        }
        if options.effectivePassword != nil {
            arguments.append("-p")
            if options.format == .zip {
                arguments.append(options.zipProtection == .aes256 ? "-mem=AES256" : "-mem=ZipCrypto")
            } else if options.hidesNames {
                arguments.append("-mhe=on")
            }
        }
        if let volume = options.effectiveVolumeSize { arguments.append("-v\(volume.rawValue)b") }
        if options.audience == .macOnly { arguments += ["-snl"] + junkFilters }
        // Names are taken literally: "*" and "?" in them are not patterns.
        return arguments + ["-spd"] + exclusion(excluded) + ["--", output] + inputs
    }

    /// First half of a `.tar.gz`: a tar stream on standard output.
    public static func tarStream(inputs: [String], options: PackingOptions, excluded: String? = nil) -> [String] {
        var arguments = ["a", "-ttar", "-so"] + common(progressOn: 2)
        if options.audience == .macOnly { arguments += ["-snl"] + junkFilters }
        return arguments + ["-spd"] + exclusion(excluded) + ["--", "archive.tar"] + inputs
    }

    /// Second half of a `.tar.gz`.
    public static func gzip(to output: String, level compression: CompressionLevel) -> [String] {
        ["a", "-tgzip", "-si", "-bsp0", "-y", level(compression), "--", output]
    }

    public static func rarPack(to output: String, inputs: [String], options: PackingOptions) -> [String] {
        var arguments = ["a", "-r", "-ep1", "-y", "-idc"]
        switch options.level {
        case .fast: arguments.append("-m1")
        case .normal: arguments.append("-m3")
        case .maximum: arguments.append("-m5")
        }
        if options.effectivePassword != nil { arguments.append(options.hidesNames ? "-hp" : "-p") }
        if let volume = options.effectiveVolumeSize { arguments.append("-v\(volume.rawValue)b") }
        if options.audience == .macOnly { arguments += ["-ol", "-x*/.DS_Store", "-x*/__MACOSX"] }
        return arguments + ["--", output] + inputs
    }

    public static func list(_ archive: String, codePage: CodePage?) -> [String] {
        ["l", "-slt", "-sccUTF-8"] + encoding(codePage) + ["--", archive]
    }

    public static func test(_ archive: String) -> [String] {
        ["t"] + common(progressOn: 1) + ["--", archive]
    }

    public static func extract(_ archive: String, to folder: String, codePage: CodePage?, listFile: String?) -> [String]
    {
        ["x"] + common(progressOn: 1) + encoding(codePage) + ["-spod", "-o" + folder]
            + selection(listFile) + ["--", archive]
    }

    /// Unpacks the outer layer of `.tar.gz` and friends to standard output.
    public static func decompressStream(_ archive: String) -> [String] {
        ["x", "-so"] + common(progressOn: 2) + ["--", archive]
    }

    public static func listTarStream() -> [String] {
        ["l", "-slt", "-sccUTF-8", "-si", "-ttar"]
    }

    public static func extractTarStream(to folder: String, listFile: String?) -> [String] {
        ["x", "-y", "-sccUTF-8", "-scsUTF-8", "-bsp0", "-si", "-ttar", "-spod", "-o" + folder] + selection(listFile)
    }

    private static func exclusion(_ listFile: String?) -> [String] {
        listFile.map { ["-x@" + $0] } ?? []
    }

    private static let junkFilters = ["-xr!.DS_Store", "-xr!__MACOSX"]

    private static func level(_ level: CompressionLevel) -> String {
        switch level {
        case .fast: "-mx=1"
        case .normal: "-mx=5"
        case .maximum: "-mx=9"
        }
    }

    private static func encoding(_ codePage: CodePage?) -> [String] {
        codePage.map { ["-mcp=\($0.rawValue)"] } ?? []
    }

    /// Resource forks from Mac archives are skipped unless files are chosen by hand.
    private static func selection(_ listFile: String?) -> [String] {
        listFile.map { ["-spd", "-i@" + $0] } ?? ["-xr!__MACOSX"]
    }
}
