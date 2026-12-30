import Foundation

/// What exactly goes into an archive and under which names.
public struct PackingPlan: Sendable, Equatable {
    public struct Item: Sendable, Equatable {
        /// Where the content is. A symbolic link here has already been resolved.
        public let source: String
        /// Path inside the archive, `/`-separated.
        public let path: String
        public let isDirectory: Bool
        public let size: Int64
        public let modified: Date?

        public init(source: String, path: String, isDirectory: Bool, size: Int64, modified: Date?) {
            self.source = source
            self.path = path
            self.isDirectory = isDirectory
            self.size = size
            self.modified = modified
        }
    }

    public struct Rename: Sendable, Equatable, Identifiable {
        public let id: Int
        public let original: String
        public let fixed: String
        public let issues: Set<NameIssue>

        public init(id: Int, original: String, fixed: String, issues: Set<NameIssue>) {
            self.id = id
            self.original = original
            self.fixed = fixed
            self.issues = issues
        }

        /// Both names look the same on screen; only the bytes differ.
        public var isInvisible: Bool { issues == [.decomposed] }
    }

    public var items: [Item] = []
    public var renames: [Rename] = []
    /// macOS service files left out.
    public var junkCount = 0
    /// Links that point nowhere or back into their own folder.
    public var skippedLinks: [String] = []
    /// Links replaced with the content they point to.
    public var followedLinks = 0
    public var containsApplication = false
    /// Items that could not be read.
    public var unreadable: [String] = []

    public init() {}

    public var fileCount: Int { items.lazy.filter { !$0.isDirectory }.count }
    public var totalSize: Int64 { items.reduce(0) { $0 + $1.size } }

    public var longPathCount: Int {
        items.lazy.filter { $0.path.utf16.count > WindowsNames.comfortablePathLength }.count
    }

    /// Renames worth showing: the letters on screen actually change.
    public var visibleRenames: [Rename] { renames.filter { !$0.isInvisible } }
}
