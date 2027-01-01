import Foundation

/// Command lines for `7zz` and `rar`.
///
/// An empty `-p` makes them read the password from standard input. Arguments are
/// visible to every process.
public enum EngineCommand {
    private static func common(progressOn stream: Int) -> [String] {
        ["-y", "-sccUTF-8", "-scsUTF-8", "-bsp\(stream)", "-bb0"]
    }

    /// - Parameter excluded: a file with paths in the archive to leave out.
    public static func pack(
        to output: String, inputs: [String], options: PackingOptions, excluded: String? = nil
    ) -> [String] {
        var arguments = ["a", options.format == .zip ? "-tzip" : "-t7z"] + common(progressOn: 1)
        arguments.append(level(options.level))
        if options.format == .zip {
            // Sets the UTF-8 flag.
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
        // `-spd`: no wildcards in names.
        return arguments + ["-spd"] + exclusion(excluded) + ["--", output] + inputs
    }

    /// Writes to standard output.
    public static func tarStream(inputs: [String], options: PackingOptions, excluded: String? = nil) -> [String] {
        var arguments = ["a", "-ttar", "-so"] + common(progressOn: 2)
        if options.audience == .macOnly { arguments += ["-snl"] + junkFilters }
        return arguments + ["-spd"] + exclusion(excluded) + ["--", "archive.tar"] + inputs
    }

    /// Reads from standard input.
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
        ["x"] + common(progressOn: 1) + encoding(codePage) + [links, "-spod", "-o" + folder]
            + selection(listFile) + ["--", archive]
    }

    /// Writes to standard output.
    public static func decompressStream(_ archive: String) -> [String] {
        ["x", "-so"] + common(progressOn: 2) + ["--", archive]
    }

    public static func listTarStream() -> [String] {
        ["l", "-slt", "-sccUTF-8", "-si", "-ttar"]
    }

    public static func extractTarStream(to folder: String, listFile: String?) -> [String] {
        ["x", "-y", "-sccUTF-8", "-scsUTF-8", "-bsp0", "-si", "-ttar", links, "-spod", "-o" + folder]
            + selection(listFile)
    }

    /// The default level refuses every link with `..`, even
    /// `bin/tool -> ../lib/tool.js`. This one refuses links out of the folder.
    private static let links = "-snld10"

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

    private static func selection(_ listFile: String?) -> [String] {
        listFile.map { ["-spd", "-i@" + $0] } ?? ["-xr!__MACOSX"]
    }
}
