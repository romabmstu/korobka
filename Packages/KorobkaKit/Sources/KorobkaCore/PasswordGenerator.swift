import Foundation

public enum PasswordGenerator {
    /// No look-alikes (0/O, 1/l/I): people retype these from a phone screen.
    private static let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789")

    /// Four groups of five characters, about 116 bits. ASCII only, because
    /// ZIP has no agreed encoding for anything else.
    public static func make() -> String {
        var generator = SystemRandomNumberGenerator()
        return (0..<4)
            .map { _ in String((0..<5).map { _ in alphabet.randomElement(using: &generator)! }) }
            .joined(separator: "-")
    }
}

public enum PasswordCheck: Sendable, Equatable {
    case fine
    case short
    /// ZIP does not define how to encode such a password; it may not open elsewhere.
    case notASCII
    case containsLineBreak

    /// `notASCII` and `containsLineBreak` cannot be used at all.
    public var isUsable: Bool { self == .fine || self == .short }

    public static func check(_ password: String, for format: ArchiveFormat) -> PasswordCheck {
        if password.contains(where: \.isNewline) { return .containsLineBreak }
        if format == .zip, !password.allSatisfy({ $0.isASCII && !($0.asciiValue ?? 0 < 0x20) }) { return .notASCII }
        return password.count < 8 ? .short : .fine
    }
}
