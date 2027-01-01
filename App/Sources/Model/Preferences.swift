import Foundation
import KorobkaCore
import Observation

enum OpenAction: String, CaseIterable, Identifiable {
    case show
    case unpack

    var id: String { rawValue }
}

/// Writes through to `UserDefaults`.
@MainActor
@Observable
final class Preferences {
    static let shared = Preferences(.standard)

    private let defaults: UserDefaults

    var openAction: OpenAction { didSet { defaults.set(openAction.rawValue, forKey: Key.openAction) } }
    var revealsResult: Bool { didSet { defaults.set(revealsResult, forKey: Key.revealsResult) } }
    var trashesUnpacked: Bool { didSet { defaults.set(trashesUnpacked, forKey: Key.trashesUnpacked) } }
    var updatesAutomatically: Bool {
        didSet { defaults.set(updatesAutomatically, forKey: Key.updatesAutomatically) }
    }

    /// Never includes the password.
    var packing: PackingOptions {
        didSet {
            defaults.set(packing.format.rawValue, forKey: Key.format)
            defaults.set(packing.level.rawValue, forKey: Key.level)
            defaults.set(packing.zipProtection.rawValue, forKey: Key.zipProtection)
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
        revealsResult = flag(Key.revealsResult, true)
        trashesUnpacked = flag(Key.trashesUnpacked, false)
        updatesAutomatically = flag(Key.updatesAutomatically, true)
        packing = PackingOptions(
            format: stored(Key.format, .zip),
            level: stored(Key.level, .normal),
            zipProtection: stored(Key.zipProtection, .aes256)
        )
    }

    /// For old ZIP archives when detection finds nothing.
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
        static let revealsResult = "revealsResult"
        static let trashesUnpacked = "trashesUnpacked"
        static let updatesAutomatically = "updatesAutomatically"
        static let format = "format"
        static let level = "level"
        static let zipProtection = "zipProtection"
    }
}
