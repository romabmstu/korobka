import Foundation
import KorobkaCore
import Observation

enum OpenAction: String, CaseIterable, Identifiable {
    /// Show what is inside and wait.
    case show
    /// Unpack next to the archive right away, like Archive Utility.
    case unpack

    var id: String { rawValue }
}

/// User settings backed by `UserDefaults`. Every property writes through on change.
@MainActor
@Observable
final class Preferences {
    static let shared = Preferences(.standard)

    private let defaults: UserDefaults

    var openAction: OpenAction { didSet { defaults.set(openAction.rawValue, forKey: Key.openAction) } }
    var testsArchives: Bool { didSet { defaults.set(testsArchives, forKey: Key.testsArchives) } }
    var revealsResult: Bool { didSet { defaults.set(revealsResult, forKey: Key.revealsResult) } }
    var trashesUnpacked: Bool { didSet { defaults.set(trashesUnpacked, forKey: Key.trashesUnpacked) } }

    /// The last used packing options. A password is never stored.
    var packing: PackingOptions {
        didSet {
            defaults.set(packing.format.rawValue, forKey: Key.format)
            defaults.set(packing.level.rawValue, forKey: Key.level)
            defaults.set(packing.zipProtection.rawValue, forKey: Key.zipProtection)
            defaults.set(packing.hidesNames, forKey: Key.hidesNames)
        }
    }

    init(_ defaults: UserDefaults) {
        self.defaults = defaults
        func stored<T: RawRepresentable>(_ key: String, _ fallback: T) -> T where T.RawValue == String {
            defaults.string(forKey: key).flatMap { T(rawValue: $0) } ?? fallback
        }
        func flag(_ key: String, _ fallback: Bool) -> Bool {
            defaults.object(forKey: key) as? Bool ?? fallback
        }
        openAction = stored(Key.openAction, .show)
        testsArchives = flag(Key.testsArchives, true)
        revealsResult = flag(Key.revealsResult, false)
        trashesUnpacked = flag(Key.trashesUnpacked, false)
        packing = PackingOptions(
            format: stored(Key.format, .zip),
            level: stored(Key.level, .normal),
            zipProtection: stored(Key.zipProtection, .aes256),
            hidesNames: flag(Key.hidesNames, true)
        )
    }

    /// Encoding to assume for old archives when nothing else gives it away.
    static var fallbackCodePage: CodePage {
        switch Locale.current.language.languageCode?.identifier {
        case "ru", "uk", "be", "bg", "sr", "mk", "kk", "ky", "mn", "tg": .dosCyrillic
        case "ja": .shiftJIS
        case "ko": .korean
        case "zh": Locale.current.language.script == .hanTraditional ? .big5 : .gbk
        case "pl", "cs", "sk", "hu", "sl", "hr", "ro": .dosCentralEuropean
        case "en": .dosUS
        default: .dosWestern
        }
    }

    private enum Key {
        static let openAction = "openAction"
        static let testsArchives = "testsArchives"
        static let revealsResult = "revealsResult"
        static let trashesUnpacked = "trashesUnpacked"
        static let format = "format"
        static let level = "level"
        static let zipProtection = "zipProtection"
        static let hidesNames = "hidesNames"
    }
}
