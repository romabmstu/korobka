import Foundation
import KorobkaCore
import KorobkaEngine
import Observation

/// Work in progress, as shown on screen.
@MainActor
@Observable
final class Work {
    enum Kind { case creating, unpacking, converting, opening }

    let kind: Kind
    private(set) var phase = WorkPhase.preparing
    private(set) var fraction: Double?

    init(_ kind: Kind) {
        self.kind = kind
    }

    func update(_ phase: WorkPhase, _ progress: EngineProgress) {
        self.phase = phase
        fraction = progress.fraction
    }
}

/// Passes progress from engine threads to the main actor, a few times a second
/// rather than for every block of data.
final class ProgressRelay: @unchecked Sendable {
    private let work: Work
    private let lock = NSLock()
    private var last = ContinuousClock.now - .seconds(1)
    private var lastPhase: WorkPhase?

    init(_ work: Work) {
        self.work = work
    }

    func report(_ phase: WorkPhase, _ progress: EngineProgress) {
        let now = ContinuousClock.now
        let isDue = lock.withLock {
            guard phase != lastPhase || now - last > .milliseconds(80) else { return false }
            last = now
            lastPhase = phase
            return true
        }
        guard isDue else { return }
        Task { @MainActor [work] in work.update(phase, progress) }
    }
}
