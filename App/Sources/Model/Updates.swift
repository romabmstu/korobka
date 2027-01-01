import AppKit
import KorobkaCore
import KorobkaEngine
import Observation

/// Downloads new versions while the app is open and installs them when it quits.
@MainActor
@Observable
final class Updates {
    enum State: Equatable {
        case idle
        case checking
        case upToDate
        case downloading(String)
        case ready(String)
        case failed(Problem)
    }

    enum Problem { case offline, badRelease, cannotReplace }

    static let shared = Updates()
    static let currentVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""

    private(set) var state = State.idle
    /// False in a copy built from source: it is not signed with the certificate of the project.
    private(set) var isAvailable: Bool

    private let updater: Updater?
    private let app = Bundle.main.bundleURL
    @ObservationIgnored private var running: Task<Void, Never>?
    @ObservationIgnored private var prepared: URL?
    @ObservationIgnored private var showsFailure = false
    @ObservationIgnored private var restarts = false

    private static let interval: TimeInterval = 60 * 60
    private static let lastCheckKey = "lastUpdateCheck"

    private init() {
        let key = Bundle.main.object(forInfoDictionaryKey: "UpdatePublicKey") as? String
        if let key, let requirement = CodeSignature.requirement() {
            let session = URLSession(configuration: .ephemeral)
            updater = Updater(publicKey: key) { url in
                let (data, response) = try await session.data(from: url)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
                return data
            } checkSignature: {
                try CodeSignature.check($0, against: requirement)
            }
        } else {
            updater = nil
        }
        isAvailable = updater != nil
    }

    /// Checks once an hour, however often the app is opened.
    func start() {
        guard isAvailable else { return }
        Task {
            while true {
                let last = UserDefaults.standard.object(forKey: Self.lastCheckKey) as? Date ?? .distantPast
                if Preferences.shared.updatesAutomatically, abs(last.timeIntervalSinceNow) >= Self.interval {
                    check(quietly: true)
                }
                try? await Task.sleep(for: .seconds(Self.interval / 10))
            }
        }
    }

    func check(quietly: Bool = false) {
        if !quietly { showsFailure = true }
        guard let updater, running == nil, prepared == nil else { return }
        state = .checking
        running = Task {
            state = await look(updater)
            // A download cut short by quitting starts again at the next launch.
            if state != .failed(.offline) { UserDefaults.standard.set(Date.now, forKey: Self.lastCheckKey) }
            if case .failed = state, !showsFailure { state = .idle }
            showsFailure = false
            running = nil
        }
    }

    private func look(_ updater: Updater) async -> State {
        guard Updater.canReplace(app) else { return .failed(.cannotReplace) }
        let build = (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String).flatMap { Int($0) } ?? 0
        do {
            let update = try await updater.latest()
            guard update.isNewer(than: build, on: ProcessInfo.processInfo.operatingSystemVersion) else {
                return .upToDate
            }
            state = .downloading(update.version)
            prepared = try await updater.prepare(update, for: app)
            return .ready(update.version)
        } catch is URLError {
            return .failed(.offline)
        } catch {
            return .failed(.badRelease)
        }
    }

    // MARK: Installing

    func restart() {
        restarts = true
        NSApp.terminate(nil)
    }

    func cancelRestart() {
        restarts = false
    }

    /// Lets a download finish after the last window has been closed.
    func settle() async {
        let deadline = ContinuousClock.now + .seconds(20)
        while running != nil, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    func installOnQuit() {
        if let prepared, (try? Updater.install(prepared, over: app)) != nil {
            // Otherwise the Finder menu disappears until the app is opened again.
            LSRegisterURL(app as CFURL, true)
        }
        guard restarts else { return }
        let waiter = Process()
        waiter.executableURL = URL(filePath: "/bin/sh")
        waiter.arguments = [
            "-c", #"while /bin/kill -0 "$0" 2>/dev/null; do /bin/sleep 0.1; done; exec /usr/bin/open "$1""#,
            String(ProcessInfo.processInfo.processIdentifier), app.path,
        ]
        try? waiter.run()
    }

    #if DEBUG
        func pretend(_ state: State) {
            self.state = state
            isAvailable = true
        }
    #endif
}
