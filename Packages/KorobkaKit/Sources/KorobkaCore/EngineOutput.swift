import Foundation

public struct EngineProgress: Sendable, Equatable {
    /// 0…1, or `nil` while the engine is still counting files.
    public var fraction: Double?
    public var currentFile: String?

    public init(fraction: Double? = nil, currentFile: String? = nil) {
        self.fraction = fraction
        self.currentFile = currentFile
    }
}

/// Reads the engine's progress line, which it redraws with backspaces:
/// ` 47% 12 + Reports/2026.docx`.
public struct ProgressParser: Sendable {
    private var pending: [UInt8] = []
    private static let maximumToken = 4096

    public init() {}

    /// Returns the newest state found in the chunk, if any.
    public mutating func consume(_ chunk: Data) -> EngineProgress? {
        var latest: EngineProgress?
        for byte in chunk {
            // Backspace, tab, line feed and carriage return all end a token.
            if byte == 0x08 || byte == 0x09 || byte == 0x0A || byte == 0x0D {
                if let progress = Self.parse(pending) { latest = progress }
                pending.removeAll(keepingCapacity: true)
            } else if pending.count < Self.maximumToken {
                pending.append(byte)
            }
        }
        // The line is redrawn without a terminator, so look at the tail too.
        if let progress = Self.parse(pending) { latest = progress }
        return latest
    }

    static func parse(_ token: [UInt8]) -> EngineProgress? {
        let digits = token.drop { $0 == 0x20 }
        let number = digits.prefix { (0x30...0x39).contains($0) }
        guard (1...3).contains(number.count), digits.dropFirst(number.count).first == 0x25,
            let percent = Int(String(decoding: number, as: UTF8.self)), percent <= 100
        else { return nil }

        let rest = String(decoding: digits.dropFirst(number.count + 1), as: UTF8.self)
        var file: String?
        for mark in [" + ", " - ", " U ", " T ", " . "] {
            if let range = rest.range(of: mark) {
                file = rest[range.upperBound...].trimmingCharacters(in: .whitespaces)
                break
            }
        }
        return EngineProgress(fraction: Double(percent) / 100, currentFile: file?.isEmpty == false ? file : nil)
    }
}

/// Parses `7zz l -slt`: a header of `Key = Value` lines, a dashed line, then
/// one block per file separated by blank lines.
public enum ListingParser {
    public struct Listing: Sendable {
        public var type = ""
        public var method = ""
        public var comment: String?
        public var entries: [ArchiveEntry] = []
    }

    public static func parse(_ output: String) -> Listing {
        var listing = Listing()
        var fields: [Substring: Substring] = [:]
        var inEntries = false

        func flush() {
            if inEntries, let entry = entry(from: fields) { listing.entries.append(entry) }
            fields.removeAll(keepingCapacity: true)
        }

        for line in output.split(separator: "\n", omittingEmptySubsequences: false) {
            if line == "----------" {
                inEntries = true
                fields.removeAll(keepingCapacity: true)
            } else if line.isEmpty {
                flush()
            } else if let separator = line.range(of: " =") {
                let key = line[..<separator.lowerBound]
                let value = line[separator.upperBound...].dropFirst()
                if inEntries {
                    fields[key] = value
                } else {
                    switch key {
                    // A split archive reports "Split" first and the real type after it.
                    case "Type": listing.type = String(value)
                    case "Method": listing.method = String(value)
                    case "Comment" where !value.isEmpty: listing.comment = String(value)
                    default: break
                    }
                }
            }
        }
        flush()
        return listing
    }

    private static func entry(from fields: [Substring: Substring]) -> ArchiveEntry? {
        guard let path = fields["Path"], !path.isEmpty else { return nil }
        let attributes = fields["Attributes"] ?? ""
        let mode = attributes.split(separator: " ").last ?? fields["Mode"] ?? ""
        let isDirectory = fields["Folder"] == "+" || attributes.hasPrefix("D") || mode.hasPrefix("d")
        return ArchiveEntry(
            path: String(path),
            isDirectory: isDirectory,
            size: fields["Size"].flatMap { Int64($0) } ?? 0,
            modified: fields["Modified"].flatMap(date),
            isEncrypted: fields["Encrypted"] == "+",
            isLink: mode.hasPrefix("l") || fields["Symbolic Link"]?.isEmpty == false
        )
    }

    /// `2026-12-30 13:12:52.2666033`, local time. Parsed by hand: a formatter
    /// per file is noticeably slow on large archives.
    private static func date(_ text: Substring) -> Date? {
        let parts = text.prefix(19).split { "- :".contains($0) }.compactMap { Int($0) }
        guard parts.count == 6 else { return nil }
        var components = DateComponents()
        (components.year, components.month, components.day) = (parts[0], parts[1], parts[2])
        (components.hour, components.minute, components.second) = (parts[3], parts[4], parts[5])
        return Calendar(identifier: .gregorian).date(from: components)
    }
}

public enum ArchiveError: Error, Sendable, Equatable {
    case engineMissing
    case passwordRequired
    case wrongPassword
    case notAnArchive
    case missingVolume(String?)
    case damaged
    case noSpace
    case unsupportedMethod
    case cannotWrite(String)
    case cannotRead(String)
    /// The file was edited or removed while it was being packed.
    case fileChanged(String)
    case nothingToPack
    /// A password was set, but there is not a single file to encrypt.
    case nothingToProtect
    /// The finished archive opened without its password.
    case notProtected
    case duplicateNames(String)
    case failed(String)
}

public enum EngineDiagnosis {
    /// Turns the engine's messages into something an interface can explain.
    public static func error(status: Int32, output: String) -> ArchiveError {
        let checks: [(needle: String, error: ArchiveError)] = [
            ("Wrong password", .wrongPassword),
            ("Incorrect password", .wrongPassword),
            ("password is incorrect", .wrongPassword),
            ("No space left on device", .noSpace),
            ("Unsupported Method", .unsupportedMethod),
            ("Unexpected end of archive", .damaged),
            ("Is not archive", .notAnArchive),
            ("Cannot open the file as archive", .notAnArchive),
            ("Cannot open the file as", .damaged),
            ("Data Error", .damaged),
            ("CRC Failed", .damaged),
            ("Headers Error", .damaged),
        ]
        if let volume = value(after: "Missing volume : ", in: output) { return .missingVolume(volume) }
        for check in checks where output.contains(check.needle) { return check.error }
        // Closed input at the password prompt: nobody had a password to give.
        if output.contains("Enter password") { return .passwordRequired }
        return .failed(summary(of: output, status: status))
    }

    /// Files the engine refused to restore although the rest came out fine.
    public static func skippedFiles(in output: String) -> [String] {
        output.split(separator: "\n").compactMap { line in
            for mark in ["CRC Failed : ", "Data Error : ", "Unsupported Method : "] {
                if let range = line.range(of: mark) { return String(line[range.upperBound...]) }
            }
            return nil
        }
    }

    public static func hasOnlyIgnoredLinks(_ output: String) -> Bool {
        let errors = output.split(separator: "\n").filter { $0.hasPrefix("ERROR:") }
        return !errors.isEmpty && errors.allSatisfy { $0.contains("Dangerous link path was ignored") }
    }

    private static func value(after mark: String, in output: String) -> String? {
        guard let range = output.range(of: mark) else { return nil }
        return output[range.upperBound...].prefix { !$0.isNewline }.trimmingCharacters(in: .whitespaces)
    }

    private static func summary(of output: String, status: Int32) -> String {
        let lines = output.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        let meaningful = lines.filter { $0.localizedCaseInsensitiveContains("error") && $0.count > 8 }
        return meaningful.first ?? lines.last { !$0.isEmpty } ?? "Exit status \(status)"
    }
}
