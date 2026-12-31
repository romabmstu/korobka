#if DEBUG
    import AppKit
    import KorobkaCore
    import KorobkaEngine

    /// Walks through the app with sample files and saves a picture of every
    /// state of the window. CI runs it to catch broken layouts and to refresh
    /// the README:
    ///
    ///     KOROBKA_SNAPSHOTS=/tmp/shots Korobka.app/Contents/MacOS/Korobka
    @MainActor
    final class Snapshots {
        static var folder: URL? {
            ProcessInfo.processInfo.environment["KOROBKA_SNAPSHOTS"].map { URL(filePath: $0) }
        }

        static func run(_ toolbox: Toolbox, into folder: URL) async {
            let walk = Snapshots(toolbox, folder)
            do {
                try await walk.everything()
                walk.note("finished")
            } catch {
                walk.note("failed: \(error)")
            }
            exit(walk.log.last == "finished" ? 0 : 1)
        }

        private let output: URL
        private let session: Session
        private let controller: SessionWindowController
        private var log: [String] = []
        private let password = "Kf7Rm-x4TqW-p9dNh"

        private init(_ toolbox: Toolbox, _ folder: URL) {
            output = folder
            session = Session(toolbox: toolbox)
            controller = SessionWindowController(session: session) { _ in }
        }

        private func note(_ line: String) {
            log.append(line)
            try? log.joined(separator: "\n").write(
                to: output.appending(path: "log.txt"), atomically: true, encoding: .utf8)
        }

        private func everything() async throws {
            // Unpacking would bring the Finder to the front.
            Preferences.shared.revealsResult = false
            controller.show(after: nil)
            try await capture("start")

            let samples = try Self.makeSamples()
            let place = samples.deletingLastPathComponent()
            try await creating(samples)
            try await emptyFolder(place)
            for format in ArchiveFormat.allCases { try await roundTrip(format, samples) }
            try await foreignArchive(samples, place)
            try await failures(place)
            try await longWork(place)
            try await lateWindow(samples)

            NSApp.appearance = NSAppearance(named: .darkAqua)
            let draft = try await newDraft([samples])
            draft.usesPassword = true
            draft.password = password
            try await capture("draft-dark")
            session.goBack()
            try await capture("start-dark")
            NSApp.appearance = nil

            let settings = SettingsWindowController()
            settings.show()
            if let window = settings.window { try await capture("settings", window) }
        }

        // MARK: Steps

        private func creating(_ samples: URL) async throws {
            let draft = try await newDraft([samples])
            note("renamed \(draft.files.originalNames.count), junk \(draft.plan?.junkCount ?? -1)")
            try await capture("draft")

            draft.usesPassword = true
            try await capture("draft-password-empty")
            draft.password = password
            draft.selection = [samples.lastPathComponent + "/Смета.xlsx"]
            try await capture("draft-password")

            session.create(draft)
            try await finish()
            let archive = try archive()
            note("created \(archive.url.lastPathComponent), protected \(archive.created?.isProtected == true)")
            try await capture("created")

            session.goBack()
            guard case .draft = session.screen else { throw ArchiveError.failed("back did not return to the draft") }
            session.remove([samples.lastPathComponent + "/Фото"], from: draft)
            try await wait { draft.plan != nil }
            note("files after removing a folder: \(draft.files.fileCount)")
            session.goBack()
        }

        /// A password cannot protect a folder without files.
        private func emptyFolder(_ place: URL) async throws {
            let folder = place.appending(path: "Новая папка")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let draft = try await newDraft([folder])
            draft.usesPassword = true
            draft.password = password
            note("empty folder with a password can be created: \(draft.canCreate)")
            try await capture("draft-empty-folder")
            session.goBack()
        }

        /// Creates an archive with a password, opens it as a stranger, unpacks.
        private func roundTrip(_ format: ArchiveFormat, _ samples: URL) async throws {
            let draft = try await newDraft([samples])
            draft.options.format = format
            draft.usesPassword = true
            draft.password = password
            try await capture("draft-\(format.rawValue)")
            session.create(draft)
            try await finish()
            let file = try archive().url
            session.goBack()
            session.goBack()

            session.open([file])
            let opened = try archive()
            try await wait { if case .loading = opened.state { false } else { true } }
            if case .locked = opened.state {
                try await capture("locked-\(format.rawValue)")
                opened.password = "wrong"
                await opened.load()
                guard case .locked = opened.state, opened.passwordWasWrong else {
                    throw ArchiveError.failed("\(format): a wrong password was accepted")
                }
                try await capture("locked-wrong-\(format.rawValue)")
                opened.password = password
                await opened.load()
            }
            guard opened.contents != nil else { throw ArchiveError.failed("\(format): \(opened.state)") }
            if opened.needsPassword {
                session.unpack(opened)
                guard session.work == nil else { throw ArchiveError.failed("\(format): did not ask for the password") }
                try await capture("archive-password-\(format.rawValue)")
                opened.password = password
            }
            session.unpack(opened)
            try await finish()
            guard opened.unpacked?.damaged.isEmpty == true else { throw ArchiveError.failed("\(format): not unpacked") }
            try await capture("unpacked-\(format.rawValue)")
            note("\(format): \(file.lastPathComponent) created, opened and unpacked")
            session.goBack()
        }

        /// The way Finder's "Compress" does it.
        private func foreignArchive(_ samples: URL, _ place: URL) async throws {
            let file = place.appending(path: "Из Finder.zip")
            let ditto = Process()
            ditto.executableURL = URL(filePath: "/usr/bin/ditto")
            ditto.arguments = ["-c", "-k", "--sequesterRsrc", "--keepParent", samples.path, file.path]
            try ditto.run()
            ditto.waitUntilExit()

            session.open([file])
            let opened = try archive()
            try await wait { opened.contents != nil }
            note("made by macOS: problems \(opened.contents?.windowsReport?.problems ?? [])")
            opened.selection = [samples.lastPathComponent + "/Договор №5.docx"]
            try await capture("archive")
            try await singleFiles(opened, samples, place)
            opened.query = "Объект"
            try await capture("search")
            opened.query = ""

            session.makeReadableCopy(opened)
            try await finish()
            let copy = try archive()
            note("copy \(copy.url.lastPathComponent): problems \(ZipReport.read(copy.url)?.problems ?? [])")
            session.goBack()
        }

        /// Quick Look and dragging to the Finder, without the mouse.
        private func singleFiles(_ opened: ArchiveModel, _ samples: URL, _ place: URL) async throws {
            let nodes = opened.files.nodes.first?.children ?? []
            guard let node = nodes.first(where: { $0.name == "Смета.xlsx" }), let source = session.dragSource(for: node)
            else { throw ArchiveError.failed("no file to look at") }
            let original = try Data(contentsOf: samples.appending(path: node.name))

            let target = place.appending(path: "dragged.xlsx")
            try await source.write(to: target)
            guard try Data(contentsOf: target) == original else { throw ArchiveError.failed("dragging changed a file") }

            session.look(at: node, .quickLook)
            try await finish()
            guard let preview = session.preview, try Data(contentsOf: preview) == original else {
                throw ArchiveError.failed("nothing to preview")
            }
            session.preview = nil
            note("a single file can be previewed and dragged out")
        }

        private func failures(_ place: URL) async throws {
            let fake = place.appending(path: "Не архив.zip")
            try Data("text".utf8).write(to: fake)
            session.open([fake])
            let failed = try archive()
            try await wait { if case .failed = failed.state { true } else { false } }
            try await capture("failure")
            session.goBack()
        }

        /// Progress, and a way to stop it.
        private func longWork(_ place: URL) async throws {
            let file = place.appending(path: "Запись встречи.mov")
            var generator = SystemRandomNumberGenerator()
            let block = Data((0..<1_000_000).map { _ in UInt8.random(in: 0...255, using: &generator) })
            FileManager.default.createFile(atPath: file.path, contents: nil)
            let handle = try FileHandle(forWritingTo: file)
            for _ in 0..<400 { try handle.write(contentsOf: block) }
            try handle.close()

            let draft = try await newDraft([file])
            draft.options.format = .sevenZip
            draft.options.level = .maximum
            session.create(draft)
            try await capture("working")
            note("still working: \(session.work != nil)")
            session.cancel()
            try await wait { session.work == nil }
            let left = try FileManager.default.contentsOfDirectory(atPath: place.path)
            guard !left.contains(where: { $0.hasPrefix(".korobka") || $0.hasSuffix("встречи.7z") }) else {
                throw ArchiveError.failed("cancelling left something behind: \(left)")
            }
            draft.options.format = .zip
            draft.options.level = .normal
            session.goBack()
        }

        /// A window that appears only when its work is already under way, as
        /// after a command from the Finder's menu.
        private func lateWindow(_ samples: URL) async throws {
            let session = Session(toolbox: session.toolbox)
            let late = SessionWindowController(session: session) { _ in }
            session.startDraft([samples])
            guard case .draft(let draft) = session.screen else { throw ArchiveError.failed("no draft") }
            try await wait { draft.plan != nil }
            late.show(after: nil)
            try await capture("late-window", late.window)
            late.window.orderOut(nil)
            controller.show(after: nil)
        }

        // MARK: Helpers

        private func newDraft(_ files: [URL]) async throws -> DraftModel {
            session.startDraft(files)
            guard case .draft(let draft) = session.screen else { throw ArchiveError.failed("no draft") }
            try await wait { draft.plan != nil }
            return draft
        }

        private func archive() throws -> ArchiveModel {
            guard case .archive(let model) = session.screen else { throw ArchiveError.failed("no archive on screen") }
            return model
        }

        private func finish() async throws {
            try await wait { session.work == nil }
            if let problem = session.problem { throw problem }
        }

        private func wait(_ condition: () -> Bool) async throws {
            let deadline = ContinuousClock.now + .seconds(30)
            while !condition() {
                guard ContinuousClock.now < deadline else { throw ArchiveError.failed("timed out") }
                try await Task.sleep(for: .milliseconds(50))
            }
        }

        private static func makeSamples() throws -> URL {
            let root = FileManager.default.temporaryDirectory.appending(
                path: "korobka-\(UUID().uuidString)/Документы/Отчёт за июль")
            try FileManager.default.createDirectory(at: root.appending(path: "Фото"), withIntermediateDirectories: true)
            let files = [
                "Смета.xlsx", "Договор №5.docx", "Вопрос?.txt", ".DS_Store", "Фото/Объект 1.jpg", "Фото/Объект 2.jpg",
            ]
            for (index, name) in files.enumerated() {
                let line = Data("Строка отчёта \(name)\n".utf8)
                var data = Data()
                for _ in 0..<(4000 * (index + 1)) { data.append(line) }
                try data.write(to: root.appending(path: name))
            }
            return root
        }

        private func capture(_ name: String, _ other: NSWindow? = nil) async throws {
            let window = other ?? controller.window
            try await Task.sleep(for: .milliseconds(900))
            let path = output.appending(path: name + ".png")
            if ProcessInfo.processInfo.environment["KOROBKA_CAMERA"] != nil {
                // The script that started the app takes the picture.
                let request = output.appending(path: name + ".window")
                try String(window.windowNumber).write(to: request, atomically: true, encoding: .utf8)
                try await wait { !FileManager.default.fileExists(atPath: request.path) }
                if FileManager.default.fileExists(atPath: path.path) { return }
            }
            let tool = Process()
            tool.executableURL = URL(filePath: "/usr/sbin/screencapture")
            tool.arguments = ["-x", "-o", "-l\(window.windowNumber)", path.path]
            try tool.run()
            tool.waitUntilExit()
            guard !FileManager.default.fileExists(atPath: path.path),
                let view = window.contentView?.superview ?? window.contentView,
                let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)
            else { return }
            // No permission to record the screen: draw the window directly.
            view.cacheDisplay(in: view.bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])?.write(to: path)
        }
    }
#endif
