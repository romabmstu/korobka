import Foundation

/// The command-line tools Korobka drives.
public struct Toolbox: Sendable {
    /// 7-Zip, bundled with the app.
    public let engine: URL
    /// RARLAB's tool. Only it may create RAR archives; used when installed.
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
