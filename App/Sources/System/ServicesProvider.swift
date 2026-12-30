import AppKit

/// Handles Korobka's items in the Finder's context menu (Services).
/// Selector names match `NSMessage` in Info.plist.
@MainActor
final class ServicesProvider: NSObject {
    private let onPack: ([URL]) -> Void
    private let onQuickZip: ([URL]) -> Void

    init(onPack: @escaping ([URL]) -> Void, onQuickZip: @escaping ([URL]) -> Void) {
        self.onPack = onPack
        self.onQuickZip = onQuickZip
    }

    @objc func packWithKorobka(
        _ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString>
    ) {
        onPack(Self.files(on: pasteboard))
    }

    @objc func zipForWindows(
        _ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString>
    ) {
        onQuickZip(Self.files(on: pasteboard))
    }

    private static func files(on pasteboard: NSPasteboard) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        return pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL] ?? []
    }
}
