#if DEBUG
    import AppKit
    import KorobkaCore
    import KorobkaEngine

    /// Walks through the app with sample files and saves a picture of every
    /// screen. CI runs it to catch broken layouts and to refresh the README:
    ///
    ///     KOROBKA_SNAPSHOTS=/tmp/shots Korobka.app/Contents/MacOS/Korobka
    @MainActor
    enum Snapshots {
        static var folder: URL? {
            ProcessInfo.processInfo.environment["KOROBKA_SNAPSHOTS"].map { URL(filePath: $0) }
        }

        static func run(_ toolbox: Toolbox, into folder: URL) async {
            var log: [String] = []
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try await walk(toolbox, folder) { log.append($0) }
                log.append("finished")
            } catch {
                log.append("failed: \(error)")
            }
            try? log.joined(separator: "\n").write(
                to: folder.appending(path: "log.txt"), atomically: true, encoding: .utf8)
            exit(log.last == "finished" ? 0 : 1)
        }

        private static func walk(_ toolbox: Toolbox, _ folder: URL, _ note: (String) -> Void) async throws {
            let samples = try makeSamples()
            let session = Session(toolbox: toolbox)
            let window = SessionWindowController(session: session) { _ in }
            window.show(after: nil)
            try await capture(window.window, "start", folder)

            session.pack([samples])
            guard case .pack(let model) = session.screen else { throw ArchiveError.failed("no pack screen") }
            try await wait { model.plan != nil }
            note("renames \(model.plan?.renames.count ?? -1), junk \(model.plan?.junkCount ?? -1)")
            model.usesPassword = true
            model.password = "Kf7Rm-x4TqW-p9dNh-3zVbe"
            try await capture(window.window, "pack", folder)

            session.pack(model)
            try await finish(session)
            try await capture(window.window, "done", folder)
            if case .done(.packed(let archive, _, _, _)) = session.screen {
                note("packed \(archive.files.map(\.lastPathComponent)), problems \(archive.remainingProblems)")
            }

            // Every format, end to end: pack with a password, open, unpack.
            for format in ArchiveFormat.allCases {
                session.startOver()
                session.pack([samples])
                guard case .pack(let model) = session.screen else { continue }
                model.options.format = format
                model.usesPassword = true
                model.password = "Correct-Horse-7"
                try await wait { model.plan != nil }
                if format == .rar { try await capture(window.window, "pack-rar", folder) }
                session.pack(model)
                try await finish(session)
                guard case .done(let packed) = session.screen, let file = packed.files.first else {
                    throw ArchiveError.failed("\(format): not packed")
                }

                session.startOver()
                session.open([file])
                guard case .archive(let opened) = session.screen else { continue }
                try await wait { if case .loading = opened.state { false } else { true } }
                if case .locked = opened.state {
                    if format == .rar { try await capture(window.window, "locked", folder) }
                    opened.password = "Correct-Horse-7"
                    await opened.load()
                }
                guard opened.contents != nil else { throw ArchiveError.failed("\(format): \(opened.state)") }
                opened.password = format.supportsPassword ? "Correct-Horse-7" : ""
                session.unpack(opened, into: samples.deletingLastPathComponent())
                try await finish(session)
                if format == .zip { try await capture(window.window, "unpacked", folder) }
                note("\(format): \(file.lastPathComponent) packed, opened and unpacked")
            }

            // The way Finder's "Compress" does it.
            let broken = samples.deletingLastPathComponent().appending(path: "Из Finder.zip")
            let ditto = Process()
            ditto.executableURL = URL(filePath: "/usr/bin/ditto")
            ditto.arguments = ["-c", "-k", "--sequesterRsrc", "--keepParent", samples.path, broken.path]
            try ditto.run()
            ditto.waitUntilExit()

            session.startOver()
            session.open([broken])
            guard case .archive(let opened) = session.screen else { throw ArchiveError.failed("no archive screen") }
            try await wait { opened.contents != nil }
            note("made by macOS: problems \(opened.contents?.windowsReport?.problems ?? [])")
            try await capture(window.window, "archive", folder)

            session.repair(opened)
            try await finish(session)
            if case .done(let outcome) = session.screen, let file = outcome.files.first {
                note("repaired \(file.lastPathComponent): problems \(ZipReport.read(file)?.problems ?? [])")
            }

            let fake = samples.deletingLastPathComponent().appending(path: "Не архив.zip")
            try Data("text".utf8).write(to: fake)
            session.startOver()
            session.open([fake])
            if case .archive(let failed) = session.screen {
                try await wait { if case .failed = failed.state { true } else { false } }
            }
            try await capture(window.window, "failure", folder)

            NSApp.appearance = NSAppearance(named: .darkAqua)
            session.startOver()
            session.pack([samples])
            if case .pack(let model) = session.screen { try await wait { model.plan != nil } }
            try await capture(window.window, "pack-dark", folder)
            session.startOver()
            try await capture(window.window, "start-dark", folder)
            NSApp.appearance = nil

            let settings = SettingsWindowController()
            settings.show()
            if let window = settings.window { try await capture(window, "settings", folder) }
        }

        private static func finish(_ session: Session) async throws {
            try await wait { session.work == nil }
            if let problem = session.problem { throw problem }
        }

        private static func makeSamples() throws -> URL {
            let root = FileManager.default.temporaryDirectory.appending(
                path: "korobka-\(UUID().uuidString)/Отчёт за июль")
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

        private static func wait(_ condition: () -> Bool) async throws {
            let deadline = ContinuousClock.now + .seconds(30)
            while !condition() {
                guard ContinuousClock.now < deadline else { throw ArchiveError.failed("timed out") }
                try await Task.sleep(for: .milliseconds(50))
            }
        }

        private static func capture(_ window: NSWindow, _ name: String, _ folder: URL) async throws {
            try await Task.sleep(for: .seconds(1))
            let path = folder.appending(path: name + ".png")
            let tool = Process()
            tool.executableURL = URL(filePath: "/usr/sbin/screencapture")
            tool.arguments = ["-x", "-o", "-l\(window.windowNumber)", path.path]
            try tool.run()
            tool.waitUntilExit()
            guard !FileManager.default.fileExists(atPath: path.path), let view = window.contentView,
                let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)
            else { return }
            // No permission to record the screen: draw the view directly.
            view.cacheDisplay(in: view.bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])?.write(to: path)
        }
    }
#endif
