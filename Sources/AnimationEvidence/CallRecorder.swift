import Foundation
import Synchronization

/// Records which thread made each call, and when. Safe to call from any thread.
///
/// The probe calls `record()` from inside `ProbeAnimation.animate(value:time:context:)`,
/// so this type must never block for long or allocate without bound: samples past
/// `capacity` are counted in `dropped` instead of stored.
public final class CallRecorder: Sendable {
    public struct Sample: Sendable, Equatable {
        public let onMainThread: Bool
        public let threadName: String
        public let time: ContinuousClock.Instant
    }

    private struct State {
        var samples: [Sample] = []
        var dropped = 0
        var window: ClosedRange<ContinuousClock.Instant>?
    }

    /// Most distinct thread names a snapshot reports. Extra names are not listed.
    public static let maxThreadNames = 8

    public let capacity: Int
    private let state = Mutex(State())

    public init(capacity: Int = 20_000) {
        self.capacity = max(1, capacity)
        let reserve = min(self.capacity, 1_024)
        state.withLock { $0.samples.reserveCapacity(reserve) }
    }

    /// Records one call from the current thread.
    public func record(now: ContinuousClock.Instant = .now) {
        let sample = Sample(onMainThread: Thread.isMainThread, threadName: Self.currentThreadName(), time: now)
        append(sample)
    }

    /// Records a sample built by the caller. Used by tests; the probe uses `record()`.
    public func append(_ sample: Sample) {
        state.withLock { state in
            if state.samples.count < capacity {
                state.samples.append(sample)
            } else {
                state.dropped += 1
            }
        }
    }

    /// Marks the stretch of time to count separately, such as the time the main thread is blocked.
    public func markWindow(_ window: ClosedRange<ContinuousClock.Instant>) {
        state.withLock { $0.window = window }
    }

    /// Clears samples, the dropped count and the window, so the recorder can be reused for another run.
    public func reset() {
        state.withLock { $0 = State() }
    }

    public func snapshot() -> CallTally {
        state.withLock { state in
            let onMain = state.samples.filter(\.onMainThread).count
            let names = Set(state.samples.map(\.threadName)).sorted()
            var inside = 0
            var insideOnMain = 0
            var after = 0
            if let window = state.window {
                for sample in state.samples {
                    if window.contains(sample.time) {
                        inside += 1
                        if sample.onMainThread { insideOnMain += 1 }
                    } else if sample.time > window.upperBound {
                        after += 1
                    }
                }
            }
            return CallTally(
                total: state.samples.count,
                onMain: onMain,
                threadNames: Array(names.prefix(Self.maxThreadNames)),
                windowMarked: state.window != nil,
                insideWindow: inside,
                insideWindowOnMain: insideOnMain,
                afterWindow: after,
                dropped: state.dropped
            )
        }
    }

    static func currentThreadName() -> String {
        if Thread.isMainThread { return "main" }
        let name = withUnsafeTemporaryAllocation(of: CChar.self, capacity: 64) { buffer -> String in
            guard let base = buffer.baseAddress else { return "" }
            base.initialize(repeating: 0, count: 64)
            guard pthread_getname_np(pthread_self(), base, 64) == 0 else { return "" }
            return String(cString: base)
        }
        return name.isEmpty ? "(unnamed)" : name
    }
}

/// What a recorder saw. Counts only stored samples; `dropped` says how many were not stored.
public struct CallTally: Sendable, Equatable, Codable {
    public var total: Int
    public var onMain: Int
    public var threadNames: [String]
    public var windowMarked: Bool
    public var insideWindow: Int
    public var insideWindowOnMain: Int
    /// Calls after the window ended: shows the animation was still running past it.
    public var afterWindow: Int
    public var dropped: Int

    public var offMain: Int { total - onMain }

    public init(total: Int, onMain: Int, threadNames: [String], windowMarked: Bool,
                insideWindow: Int, insideWindowOnMain: Int, afterWindow: Int = 0, dropped: Int) {
        self.total = total
        self.onMain = onMain
        self.threadNames = threadNames
        self.windowMarked = windowMarked
        self.insideWindow = insideWindow
        self.insideWindowOnMain = insideWindowOnMain
        self.afterWindow = afterWindow
        self.dropped = dropped
    }
}
