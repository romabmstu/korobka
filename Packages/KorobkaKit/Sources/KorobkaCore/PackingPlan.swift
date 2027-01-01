import Foundation

public struct PackingPlan: Sendable, Equatable {
    public struct Item: Sendable, Equatable {
        /// Symbolic links have been resolved.
        public let source: String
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
        public let path: String
        public let original: String
        public let fixed: String
        public let issues: Set<NameIssue>

        public init(id: Int, path: String, original: String, fixed: String, issues: Set<NameIssue>) {
            self.id = id
            self.path = path
            self.original = original
            self.fixed = fixed
            self.issues = issues
        }

        public var isInvisible: Bool { issues == [.decomposed] }
    }

    public let audience: Audience
    public var items: [Item] = []
    public var renames: [Rename] = []
    public var excluded: [String] = []
    public var junkCount = 0
    /// Links that are broken, cyclic or lead out of the chosen folder.
    public var skippedLinks: [String] = []
    /// A Mac app at the top of the archive rather than deep in a project.
    public var isMacSoftware = false
    public var unreadable: [String] = []

    public init(audience: Audience = .everyone) {
        self.audience = audience
    }

    public var fileCount: Int { items.lazy.filter { !$0.isDirectory }.count }
    public var totalSize: Int64 { items.reduce(0) { $0 + $1.size } }

    public var longPathCount: Int {
        items.lazy.filter { $0.path.utf16.count > WindowsNames.comfortablePathLength }.count
    }

    public var visibleRenames: [Rename] { renames.filter { !$0.isInvisible } }
}
