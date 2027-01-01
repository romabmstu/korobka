import Foundation
import KorobkaCore

public struct PackingPlanner {
    private let audience: Audience
    private let excluded: Set<String>
    private var plan: PackingPlan
    /// Breaks cycles of links and keeps a folder from being packed twice.
    private var visitedFolders: Set<PosixFile.Identity> = []
    private let roots: [String]

    private init(_ sources: [URL], audience: Audience, excluded: Set<String>) {
        self.audience = audience
        self.excluded = excluded
        roots = sources.compactMap { PosixFile.resolved($0.path) }
        plan = PackingPlan(audience: audience)
    }

    /// Mac apps break without their links; everything else is prepared for Windows.
    public static func plan(for sources: [URL], excluding excluded: Set<String> = []) throws -> PackingPlan {
        let plan = try plan(for: sources, audience: .everyone, excluding: excluded)
        return plan.isMacSoftware ? try Self.plan(for: sources, audience: .macOnly, excluding: excluded) : plan
    }

    /// Blocks while it reads the disk.
    ///
    /// - Parameter excluded: paths on disk to leave out.
    public static func plan(
        for sources: [URL], audience: Audience, excluding excluded: Set<String> = []
    ) throws -> PackingPlan {
        var planner = PackingPlanner(sources, audience: audience, excluded: excluded)
        var taken: Set<String> = []
        for source in sources {
            try planner.add(source.path.trimmingSuffix("/"), name: source.lastPathComponent, under: "", taken: &taken)
        }
        return planner.plan
    }

    private mutating func add(_ path: String, name: String, under parent: String, taken: inout Set<String>) throws {
        try Task.checkCancellation()
        guard !excluded.contains(path) else {
            plan.excluded.append(parent.isEmpty ? name : parent + "/" + name)
            return
        }
        guard let own = PosixFile.info(path, followingLinks: false) else {
            plan.unreadable.append(path)
            return
        }
        if isJunk(path, name: name, kind: own.kind) {
            plan.junkCount += 1
            return
        }

        var info = own
        if own.kind == .link, audience == .everyone {
            // Links are replaced with their targets, unless these are outside the chosen
            // folder: a link in someone else's folder may point at private files.
            guard let target = PosixFile.info(path, followingLinks: true),
                target.kind != .directory || !visitedFolders.contains(target.identity),
                parent.isEmpty || staysInside(path)
            else {
                plan.skippedLinks.append(path)
                return
            }
            info = target
        }
        if info.kind == .other { return }  // sockets, pipes, devices
        if info.kind == .file, !PosixFile.isReadable(path) {
            plan.unreadable.append(path)
            return
        }

        let archiveName = uniqueName(for: name, under: parent, taken: &taken)
        let archivePath = parent.isEmpty ? archiveName : parent + "/" + archiveName

        guard info.kind == .directory else {
            plan.items.append(
                .init(
                    source: path, path: archivePath, isDirectory: false,
                    size: info.kind == .link ? 0 : info.size, modified: info.modified))
            return
        }

        visitedFolders.insert(info.identity)
        guard let names = PosixFile.names(in: path) else {
            plan.unreadable.append(path)
            return
        }
        if name.lowercased().hasSuffix(".app"), names.contains("Contents"), !parent.contains("/") {
            plan.isMacSoftware = true
        }
        plan.items.append(.init(source: path, path: archivePath, isDirectory: true, size: 0, modified: info.modified))
        var takenInside: Set<String> = []
        for child in names.sorted() {
            try add(path + "/" + child, name: child, under: archivePath, taken: &takenInside)
        }
    }

    private func staysInside(_ link: String) -> Bool {
        guard let real = PosixFile.resolved(link) else { return false }
        return roots.contains { real == $0 || real.hasPrefix($0 == "/" ? $0 : $0 + "/") }
    }

    private func isJunk(_ path: String, name: String, kind: PosixFile.Kind) -> Bool {
        if MacJunk.isJunk(name: name) { return true }
        return kind == .file && MacJunk.looksLikeAppleDouble(name: name)
            && PosixFile.startsWith(MacJunk.appleDoubleSignature, path)
    }

    private mutating func uniqueName(for name: String, under parent: String, taken: inout Set<String>) -> String {
        guard audience == .everyone else { return name }
        var issues = WindowsNames.issues(in: name)
        let fixed = WindowsNames.fixed(name)
        var candidate = fixed
        var number = 2
        while !taken.insert(WindowsNames.collisionKey(candidate)).inserted {
            candidate = WindowsNames.numbered(fixed, number)
            number += 1
            issues.insert(.clash)
        }
        if !issues.isEmpty {
            plan.renames.append(
                .init(
                    id: plan.renames.count, path: parent.isEmpty ? candidate : parent + "/" + candidate,
                    original: name, fixed: candidate, issues: issues))
        }
        return candidate
    }
}

/// A copy of the tree made of folders and links, under Windows-friendly names.
/// The engine follows the links, so nothing is copied or renamed.
struct Stage {
    let folder: WorkFolder

    init(_ plan: PackingPlan) throws {
        folder = try WorkFolder()
        do {
            for item in plan.items {
                try Task.checkCancellation()
                let path = folder.path + "/" + item.path
                if item.isDirectory {
                    try PosixFile.makeDirectory(path)
                } else {
                    try PosixFile.makeLink(at: path, to: item.source)
                }
            }
            // In reverse: adding a child changes the date of its parent.
            for item in plan.items.reversed() where item.isDirectory {
                guard let modified = item.modified else { continue }
                try? FileManager.default.setAttributes(
                    [.modificationDate: modified], ofItemAtPath: folder.path + "/" + item.path)
            }
        } catch {
            folder.remove()
            throw error
        }
    }
}
