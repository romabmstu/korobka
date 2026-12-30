import Foundation

/// Why a file name that is fine on a Mac causes trouble on Windows.
public enum NameIssue: String, Sendable, Hashable, CaseIterable {
    /// Stored as "и" + "˘" instead of "й". Windows shows and searches such names badly.
    case decomposed
    /// One of `\ : * ? " < > |` or a control character.
    case forbiddenCharacter
    /// CON, NUL, COM1 and other device names.
    case reservedName
    /// Windows drops a dot or a space at the end of a name.
    case trailingDotOrSpace
    /// Longer than 255 UTF-16 units.
    case tooLong
    /// Two names in one folder that differ only in letter case.
    case clash
}

/// Rules for a single path component on Windows.
public enum WindowsNames {
    /// `MAX_PATH` minus a typical `C:\Users\name\Downloads\` prefix.
    public static let comfortablePathLength = 220

    static let maximumLength = 255

    private static let replacements: [Unicode.Scalar: String] = [
        "\\": "-", "/": "-", ":": "-", "|": "-",
        "\"": "'", "<": "(", ">": ")",
        "*": "_", "?": "_",
    ]

    private static let deviceNames: Set<String> = {
        var names: Set<String> = ["CON", "PRN", "AUX", "NUL"]
        for digit in ["1", "2", "3", "4", "5", "6", "7", "8", "9", "¹", "²", "³"] {
            names.insert("COM" + digit)
            names.insert("LPT" + digit)
        }
        return names
    }()

    public static func issues(in name: String) -> Set<NameIssue> {
        var issues: Set<NameIssue> = []
        // Swift compares strings by canonical equivalence, so NFD == NFC.
        // The bytes are what ends up in the archive; compare those.
        if !name.utf8.elementsEqual(name.precomposedStringWithCanonicalMapping.utf8) {
            issues.insert(.decomposed)
        }
        if name.unicodeScalars.contains(where: isForbidden) { issues.insert(.forbiddenCharacter) }
        if isDeviceName(name) { issues.insert(.reservedName) }
        if let last = name.unicodeScalars.last, last == "." || last == " " { issues.insert(.trailingDotOrSpace) }
        if name.precomposedStringWithCanonicalMapping.utf16.count > maximumLength { issues.insert(.tooLong) }
        return issues
    }

    /// The closest name Windows accepts. Returns the input when nothing is wrong.
    public static func fixed(_ name: String) -> String {
        var result = ""
        for scalar in name.precomposedStringWithCanonicalMapping.unicodeScalars {
            if let replacement = replacements[scalar] {
                result += replacement
            } else if isForbidden(scalar) {
                result += "_"
            } else {
                result.unicodeScalars.append(scalar)
            }
        }
        while let last = result.unicodeScalars.last, last == "." || last == " " {
            result.unicodeScalars.removeLast()
        }
        if result.isEmpty { result = "_" }
        if isDeviceName(result) { result = "_" + result }
        return shortened(result, to: maximumLength)
    }

    /// Adds " (2)" before the extension: `Report.docx` becomes `Report (2).docx`.
    public static func numbered(_ name: String, _ number: Int) -> String {
        let (stem, ext) = split(name)
        let suffix = " (\(number))"
        return shortened(stem, to: maximumLength - suffix.utf16.count - ext.utf16.count) + suffix + ext
    }

    /// Key under which Windows considers two names the same.
    public static func collisionKey(_ name: String) -> String {
        name.precomposedStringWithCanonicalMapping.uppercased()
    }

    private static func isForbidden(_ scalar: Unicode.Scalar) -> Bool {
        scalar.value < 0x20 || scalar.value == 0x7F || replacements[scalar] != nil
    }

    private static func isDeviceName(_ name: String) -> Bool {
        let stem = name.prefix { $0 != "." }
        return deviceNames.contains(stem.trimmingCharacters(in: .whitespaces).uppercased())
    }

    private static func split(_ name: String) -> (stem: String, ext: String) {
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else { return (name, "") }
        let ext = String(name[dot...])
        // A "dot" deep inside a sentence is not an extension.
        guard ext.utf16.count <= 16, !ext.contains(" ") else { return (name, "") }
        return (String(name[..<dot]), ext)
    }

    private static func shortened(_ name: String, to limit: Int) -> String {
        guard name.utf16.count > limit else { return name }
        var (stem, ext) = split(name)
        while stem.utf16.count + ext.utf16.count > limit, !stem.isEmpty { stem.removeLast() }
        while let last = stem.unicodeScalars.last, last == "." || last == " " { stem.unicodeScalars.removeLast() }
        return stem + ext
    }
}
