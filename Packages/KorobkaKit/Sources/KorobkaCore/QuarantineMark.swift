/// The value of `com.apple.quarantine`: `flags;time;agent;id`, flags in hex.
public enum QuarantineMark {
    private static let approvedByUser: UInt32 = 0x40

    /// The value for files unpacked from an archive marked with `value`.
    ///
    /// Drops the "approved" flag: opening the archive is not consent to run an app
    /// inside it.
    public static func forContents(of value: [UInt8]) -> [UInt8] {
        let field = value.prefix { $0 != UInt8(ascii: ";") }
        guard let flags = UInt32(String(decoding: field, as: UTF8.self), radix: 16), flags & approvedByUser != 0 else {
            return value
        }
        let digits = String(flags & ~approvedByUser, radix: 16)
        return Array(String(repeating: "0", count: max(0, field.count - digits.count)).utf8) + Array(digits.utf8)
            + value.dropFirst(field.count)
    }
}
