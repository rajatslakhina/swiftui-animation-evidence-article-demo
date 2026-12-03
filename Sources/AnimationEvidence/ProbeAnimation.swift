#if canImport(SwiftUI)
import SwiftUI

/// A linear `CustomAnimation` that records the thread of every `animate` call.
///
/// SwiftUI decides which thread calls `animate(value:time:context:)`. The probe does
/// not change that; it only writes down what happened, so you can compare it with
/// what you (or your coding assistant) expected.
public struct ProbeAnimation: CustomAnimation {
    public let duration: TimeInterval
    public let recorder: CallRecorder

    public init(duration: TimeInterval, recorder: CallRecorder) {
        self.duration = duration
        self.recorder = recorder
    }

    public func animate<V: VectorArithmetic>(value: V, time: TimeInterval, context: inout AnimationContext<V>) -> V? {
        step(value: value, time: time)
    }

    /// The whole body of `animate`, minus the context SwiftUI owns. Records the call, then
    /// returns the change to apply at `time`, or `nil` when the animation is over.
    public func step<V: VectorArithmetic>(value: V, time: TimeInterval) -> V? {
        recorder.record()
        guard let progress = Self.progress(time: time, duration: duration) else { return nil }
        return value.scaled(by: progress)
    }

    public static func == (lhs: ProbeAnimation, rhs: ProbeAnimation) -> Bool {
        lhs.duration == rhs.duration && lhs.recorder === rhs.recorder
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(duration)
        hasher.combine(ObjectIdentifier(recorder))
    }
}
#endif

/// The linear curve, kept outside the SwiftUI type so it can be tested anywhere.
public enum ProbeCurve {
    /// Fraction of the change to apply at `time`, or `nil` once the animation is over.
    /// A zero, negative or non-finite duration finishes at once.
    public static func progress(time: Double, duration: Double) -> Double? {
        guard duration.isFinite, duration > 0, time.isFinite else { return nil }
        guard time < duration else { return nil }
        return max(0, time) / duration
    }
}

#if canImport(SwiftUI)
extension ProbeAnimation {
    /// Same as `ProbeCurve.progress(time:duration:)`.
    public static func progress(time: TimeInterval, duration: TimeInterval) -> Double? {
        ProbeCurve.progress(time: time, duration: duration)
    }
}
#endif
