import AppKit
import Observation
import UniformTypeIdentifiers

/// Whether double-clicked archives open in Korobka.
@MainActor
@Observable
final class DefaultApp {
    private(set) var isKorobka = false

    private static let types: [UTType] = {
        let extensions = ["zip", "rar", "7z", "tar", "gz", "tgz", "bz2", "xz", "txz"]
        var types: [UTType] = []
        for type in extensions.compactMap({ UTType(filenameExtension: $0) }) where !types.contains(type) {
            types.append(type)
        }
        return types
    }()

    func refresh() {
        let own = Bundle.main.bundleURL.standardizedFileURL
        isKorobka = Self.types.allSatisfy {
            NSWorkspace.shared.urlForApplication(toOpen: $0)?.standardizedFileURL == own
        }
    }

    func makeKorobkaDefault() async {
        for type in Self.types {
            try? await NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpen: type)
        }
        refresh()
    }
}
