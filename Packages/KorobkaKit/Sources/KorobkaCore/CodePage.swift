import Foundation

/// Encoding of file names in a ZIP archive that does not say which one it used.
public enum CodePage: Int, Sendable, CaseIterable, Identifiable, Codable {
    case utf8 = 65001
    case dosCyrillic = 866
    case windowsCyrillic = 1251
    case koi8r = 20866
    case dosUS = 437
    case dosWestern = 850
    case dosCentralEuropean = 852
    case shiftJIS = 932
    case gbk = 936
    case korean = 949
    case big5 = 950

    public var id: Int { rawValue }

    /// Upper half of the code page, for the two encodings Russian archives use.
    private var upperHalf: [Character]? {
        switch self {
        case .dosCyrillic: Self.cp866
        case .windowsCyrillic: Self.cp1251
        default: nil
        }
    }

    private static let cp866 = Array(
        "АБВГДЕЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯабвгдежзийклмноп"
            + "░▒▓│┤╡╢╖╕╣║╗╝╜╛┐└┴┬├─┼╞╟╚╔╩╦╠═╬╧╨╤╥╙╘╒╓╫╪┘┌█▄▌▐▀"
            + "рстуфхцчшщъыьэюяЁёЄєЇїЎў°∙·√№¤■\u{A0}")

    private static let cp1251 = Array(
        "ЂЃ‚ѓ„…†‡€‰Љ‹ЊЌЋЏђ‘’“”•–—\u{98}™љ›њќћџ"
            + "\u{A0}ЎўЈ¤Ґ¦§Ё©Є«¬\u{AD}®Ї°±Ііґµ¶·ё№є»јЅѕї"
            + "АБВГДЕЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯабвгдежзийклмнопрстуфхцчшщъыьэюя")

    /// Decodes with the built-in Cyrillic tables; `nil` for other code pages.
    public func decode(_ bytes: some Sequence<UInt8>) -> String? {
        guard let table = upperHalf else { return nil }
        return String(bytes.map { $0 < 0x80 ? Character(Unicode.Scalar($0)) : table[Int($0) - 0x80] })
    }

    /// Picks the most likely encoding for raw names.
    ///
    /// Valid UTF-8 wins: text in another encoding almost never passes as
    /// UTF-8. Otherwise the reading that looks most like Russian words is
    /// chosen, and `fallback` when neither does.
    public static func detect(_ names: [Data], fallback: CodePage) -> CodePage {
        let foreign = names.filter { $0.contains { $0 >= 0x80 } }
        guard !foreign.isEmpty else { return .utf8 }
        if foreign.allSatisfy({ String(validating: $0) != nil }) { return .utf8 }

        let sample = foreign.prefix(500)
        let scores = [CodePage.dosCyrillic, .windowsCyrillic].map { page in
            (page: page, score: sample.reduce(0) { $0 + plausibility(of: page.decode($1) ?? "") })
        }
        // Real words average at least one point per letter; noise does not.
        let letters = sample.reduce(0) { $0 + $1.count(where: { $0 >= 0x80 }) }
        guard let best = scores.max(by: { $0.score < $1.score }), best.score >= letters else { return fallback }
        return best.page
    }

    /// Rewards lowercase Cyrillic, punishes pseudographics and mid-word capitals.
    private static func plausibility(of text: String) -> Int {
        var score = 0
        var previousIsLowercase = false
        for character in text {
            guard let scalar = character.unicodeScalars.first, scalar.value >= 0x80 else {
                previousIsLowercase = false
                continue
            }
            switch scalar.value {
            case 0x430...0x44F, 0x451:
                score += 3
                previousIsLowercase = true
            case 0x410...0x42F, 0x401:
                score += previousIsLowercase ? -3 : 1
                previousIsLowercase = false
            case 0xAB, 0xBB, 0x2116, 0x2013, 0x2014, 0xA0:
                previousIsLowercase = false
            default:
                score -= 4
                previousIsLowercase = false
            }
        }
        return score
    }
}

extension String {
    init?(validating bytes: Data) {
        self.init(data: bytes, encoding: .utf8)
    }
}
