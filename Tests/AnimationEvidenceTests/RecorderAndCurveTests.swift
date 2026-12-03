import Foundation
import Testing
@testable import AnimationEvidence

@Suite("CallRecorder")
struct CallRecorderTests {
    @Test func countsCallsFromManyThreads() {
        let recorder = CallRecorder()
        DispatchQueue.concurrentPerform(iterations: 1_000) { _ in recorder.record() }
        let tally = recorder.snapshot()
        #expect(tally.total == 1_000)
        #expect(tally.dropped == 0)
        #expect(!tally.threadNames.isEmpty)
    }

    @Test func recordOnMainThreadIsCountedAsMain() async {
        let recorder = CallRecorder()
        await MainActor.run { recorder.record() }
        let tally = recorder.snapshot()
        #expect(tally.onMain == 1)
        #expect(tally.threadNames == ["main"])
    }

    @Test func recordOffMainNamesTheThread() {
        let recorder = CallRecorder()
        let done = DispatchSemaphore(value: 0)
        let thread = Thread {
            recorder.record()
            done.signal()
        }
        thread.name = "probe.test.worker"
        thread.start()
        done.wait()
        let tally = recorder.snapshot()
        #expect(tally.offMain == 1)
        #expect(tally.threadNames == ["probe.test.worker"])
    }

    @Test func dropsPastCapacityAndSaysSo() {
        let recorder = CallRecorder(capacity: 3)
        for _ in 0..<5 { recorder.record() }
        let tally = recorder.snapshot()
        #expect(tally.total == 3)
        #expect(tally.dropped == 2)
    }

    @Test func zeroCapacityStillStoresOne() {
        #expect(CallRecorder(capacity: 0).capacity == 1)
    }

    @Test func windowCountsOnlySamplesInsideIt() {
        let recorder = CallRecorder()
        let t0 = ContinuousClock.now
        func at(_ ms: Int, main: Bool) -> CallRecorder.Sample {
            .init(onMainThread: main, threadName: main ? "main" : "w", time: t0.advanced(by: .milliseconds(ms)))
        }
        recorder.append(at(0, main: false))      // before
        recorder.append(at(100, main: false))    // start edge, inside
        recorder.append(at(150, main: true))     // inside, main
        recorder.append(at(200, main: false))    // end edge, inside
        recorder.append(at(201, main: false))    // after
        recorder.append(at(300, main: true))     // after
        recorder.markWindow(t0.advanced(by: .milliseconds(100))...t0.advanced(by: .milliseconds(200)))
        let tally = recorder.snapshot()
        #expect(tally.windowMarked)
        #expect(tally.insideWindow == 3)
        #expect(tally.insideWindowOnMain == 1)
        #expect(tally.afterWindow == 2)
    }

    @Test func noWindowMeansNothingInside() {
        let recorder = CallRecorder()
        recorder.record()
        let tally = recorder.snapshot()
        #expect(!tally.windowMarked)
        #expect(tally.insideWindow == 0)
    }

    @Test func threadNamesAreCapped() {
        let recorder = CallRecorder()
        for i in 0..<20 {
            recorder.append(.init(onMainThread: false, threadName: "t\(i)", time: .now))
        }
        #expect(recorder.snapshot().threadNames.count == CallRecorder.maxThreadNames)
    }

    @Test func resetClearsEverything() {
        let recorder = CallRecorder(capacity: 1)
        recorder.record(); recorder.record()
        recorder.markWindow(ContinuousClock.now...ContinuousClock.now)
        recorder.reset()
        #expect(recorder.snapshot() == CallTally(total: 0, onMain: 0, threadNames: [], windowMarked: false,
                                                 insideWindow: 0, insideWindowOnMain: 0, afterWindow: 0, dropped: 0))
    }
}

@Suite("ProbeCurve")
struct ProbeCurveTests {
    @Test func linearInsideTheDuration() {
        #expect(ProbeCurve.progress(time: 0, duration: 2) == 0)
        #expect(ProbeCurve.progress(time: 0.5, duration: 2) == 0.25)
        #expect(ProbeCurve.progress(time: 1.5, duration: 2) == 0.75)
    }

    @Test func finishesAtTheEnd() {
        #expect(ProbeCurve.progress(time: 2, duration: 2) == nil)
        #expect(ProbeCurve.progress(time: 3, duration: 2) == nil)
    }

    @Test func badDurationsFinishAtOnce() {
        #expect(ProbeCurve.progress(time: 0, duration: 0) == nil)
        #expect(ProbeCurve.progress(time: 0, duration: -1) == nil)
        #expect(ProbeCurve.progress(time: 0, duration: .infinity) == nil)
        #expect(ProbeCurve.progress(time: .nan, duration: 1) == nil)
    }

    @Test func negativeTimeClampsToStart() {
        #expect(ProbeCurve.progress(time: -0.1, duration: 1) == 0)
    }
}

#if canImport(SwiftUI)
import SwiftUI

@Suite("ProbeAnimation")
struct ProbeAnimationTests {
    @Test func stepRecordsEveryCallAndScalesTheChange() {
        let recorder = CallRecorder()
        let probe = ProbeAnimation(duration: 2, recorder: recorder)
        #expect(probe.step(value: 100.0, time: 0.5) == 25.0)
        #expect(probe.step(value: 100.0, time: 1.0) == 50.0)
        #expect(probe.step(value: 100.0, time: 2.0) == nil)
        #expect(recorder.snapshot().total == 3)
    }

    @Test func equalityAndHashFollowTheRecorderIdentity() {
        let a = CallRecorder(), b = CallRecorder()
        #expect(ProbeAnimation(duration: 1, recorder: a) == ProbeAnimation(duration: 1, recorder: a))
        #expect(ProbeAnimation(duration: 1, recorder: a) != ProbeAnimation(duration: 1, recorder: b))
        #expect(ProbeAnimation(duration: 1, recorder: a) != ProbeAnimation(duration: 2, recorder: a))
        #expect(ProbeAnimation(duration: 1, recorder: a).hashValue == ProbeAnimation(duration: 1, recorder: a).hashValue)
    }
}
#endif
