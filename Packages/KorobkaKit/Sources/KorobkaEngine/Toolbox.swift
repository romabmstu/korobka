import Foundation

public struct Toolbox: Sendable {
    public let engine: URL
    /// RARLAB's `rar`, if installed. Without it RAR archives are not compressed.
    public let rar: URL?

    public init(engine: URL, rar: URL? = nil) {
        self.engine = engine
        self.rar = rar
    }

    private static let rarLocations = ["/opt/homebrew/bin/rar", "/usr/local/bin/rar", "/opt/local/bin/rar"]

    public static func bundled(in bundle: Bundle = .main) -> Toolbox? {
        guard let engine = bundle.url(forAuxiliaryExecutable: "7zz") else { return nil }
        return Toolbox(engine: engine, rar: installedRar())
    }

    public static func installedRar() -> URL? {
        rarLocations.first { FileManager.default.isExecutableFile(atPath: $0) }.map { URL(fileURLWithPath: $0) }
    }
}
