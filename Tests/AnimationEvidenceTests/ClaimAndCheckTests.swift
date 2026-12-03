import Foundation
import Testing
@testable import AnimationEvidence

func record(total: Int, onMain: Int, window: Bool = true, inside: Int = 0, insideOnMain: Int = 0,
            after: Int = 10) -> EvidenceRecord {
    EvidenceRecord(
        environment: ProbeEnvironment(platform: "iOS", osVersion: "27.2", deviceModel: "iPhone18,1",
                                      isSimulator: true, buildConfiguration: "Debug"),
        tally: CallTally(total: total, onMain: onMain, threadNames: ["com.apple.SwiftUI.AsyncRenderer", "main"],
                         windowMarked: window, insideWindow: inside, insideWindowOnMain: insideOnMain,
                         afterWindow: after, dropped: 0),
        windowSeconds: 0.4)
}

@Suite("Claims")
struct ClaimTests {
    let onMain = Claim.customAnimationOnMain
    let blocked = Claim.blockedMainStopsAnimation

    @Test func allOnMainSupportsTheMainThreadClaim() {
        #expect(onMain.evaluate(record(total: 31, onMain: 31)) == .supported)
    }

    @Test func mostlyOffMainRefutesIt() {
        // Mihaela's real iPhone, offset case: 76 of 78 off the main thread.
        #expect(onMain.evaluate(record(total: 78, onMain: 2)) == .refuted)
    }

    @Test func exactlyHalfOffMainRefutes() {
        #expect(onMain.evaluate(record(total: 20, onMain: 10)) == .refuted)
    }

    @Test func aFewOffMainIsInconclusive() {
        guard case .inconclusive = onMain.evaluate(record(total: 20, onMain: 11)) else {
            Issue.record("expected inconclusive"); return
        }
    }

    @Test func tooFewCallsIsInconclusive() {
        guard case .inconclusive = onMain.evaluate(record(total: Claim.minimumCalls - 1, onMain: 0)) else {
            Issue.record("expected inconclusive"); return
        }
        #expect(onMain.evaluate(record(total: Claim.minimumCalls, onMain: 0)) == .refuted)
    }

    @Test func noCallsWhileBlockedSupportsTheBlockingClaim() {
        #expect(blocked.evaluate(record(total: 40, onMain: 40, inside: 0)) == .supported)
    }

    @Test func callsOffMainWhileBlockedRefuteIt() {
        #expect(blocked.evaluate(record(total: 120, onMain: 3, inside: 24, insideOnMain: 0)) == .refuted)
    }

    @Test func callsInsideTheWindowOnMainDoNotRefute() {
        // Only off-main calls can keep running while main sleeps; main-thread ones would mean a bad window.
        guard case .inconclusive = blocked.evaluate(record(total: 40, onMain: 40, inside: 6, insideOnMain: 6)) else {
            Issue.record("expected inconclusive"); return
        }
    }

    @Test func aProbeThatNeverRanDoesNotSupportTheBlockingClaim() {
        guard case .inconclusive = blocked.evaluate(record(total: 0, onMain: 0, inside: 0, after: 0)) else {
            Issue.record("expected inconclusive"); return
        }
    }

    @Test func anAnimationThatEndedBeforeTheWindowDoesNotSupportIt() {
        guard case .inconclusive = blocked.evaluate(record(total: 40, onMain: 40, inside: 0, after: 0)) else {
            Issue.record("expected inconclusive"); return
        }
    }

    @Test func noWindowIsInconclusive() {
        guard case .inconclusive = blocked.evaluate(record(total: 40, onMain: 0, window: false)) else {
            Issue.record("expected inconclusive"); return
        }
    }
}

@Suite("Prompt and recommendation check")
struct PromptAndCheckTests {
    let rec = record(total: 120, onMain: 3, inside: 24)
    var results: [ClaimResult] { ClaimCheck.run(on: rec) }

    @Test func promptCarriesTheMeasuredFactsAndVerdicts() {
        let prompt = EvidencePrompt.make(question: "Where should we put per-frame work?", record: rec, results: results)
        #expect(prompt.contains("[threads] A CustomAnimation's animate(value:time:context:) was called 120 times: 3 on the main thread, 117 off it."))
        #expect(prompt.contains("[window] With the main thread blocked, in a 0.40 s window inside the block: 24 calls, 0 on the main thread."))
        #expect(prompt.contains("- custom-animation-on-main: refuted."))
        #expect(prompt.contains("- blocked-main-stops-animation: refuted."))
        #expect(prompt.contains("Do not rely on what you remember"))
        #expect(prompt.contains("must be TRUE for the advice to hold"))
        #expect(!prompt.contains("recorder full"))
    }

    @Test func promptSaysWhenTheThreadListIsCapped() {
        var r = rec
        r.tally.threadNames = (0..<CallRecorder.maxThreadNames).map { "t\($0)" }
        #expect(EvidencePrompt.make(question: "q", record: r, results: []).contains("the list stops at 8 names"))
        #expect(!EvidencePrompt.make(question: "q", record: rec, results: []).contains("the list stops"))
    }

    @Test func promptSaysWhenCountsAreLowerBounds() {
        var r = rec
        r.tally.dropped = 7
        #expect(EvidencePrompt.make(question: "q", record: r, results: []).contains("7 calls were not stored"))
    }

    @Test func groundedAdvicePasses() {
        let ok = Recommendation(advice: "Keep custom animation math free of main-actor state.",
                                assumption: "SwiftUI may call animate off the main thread on iOS.",
                                evidence: ["threads", "env"], assumesTrue: [],
                                falsifier: "Run the probe on the target OS; all calls on main would weaken this.")
        #expect(RecommendationCheck.check(ok, results: results).accepted)
    }

    @Test func adviceNeedingARefutedClaimIsRejected() {
        let stale = Recommendation(advice: "Read @MainActor view-model state inside animate.",
                                   assumption: "animate always runs on the main thread.",
                                   evidence: ["threads"], assumesTrue: ["custom-animation-on-main"],
                                   falsifier: "Check Thread.isMainThread in animate.")
        #expect(RecommendationCheck.check(stale, results: results).issues == [.assumesRefutedClaim("custom-animation-on-main")])
    }

    @Test func missingFieldsAndUnknownIdsAreAllReported() {
        let bad = Recommendation(advice: " ", assumption: "", evidence: ["vibes"], assumesTrue: ["nope"], falsifier: "\n")
        #expect(RecommendationCheck.check(bad, results: results).issues == [
            .emptyAdvice, .missingAssumption, .missingFalsifier, .unknownEvidence("vibes"), .unknownClaim("nope")
        ])
    }

    @Test func aMissingAssumesTrueKeyIsAnIssueButAnEmptyListIsNot() throws {
        let missing = Data(#"[{"advice":"a","assumption":"b","evidence":["env"],"falsifier":"c"}]"#.utf8)
        let empty = Data(#"[{"advice":"a","assumption":"b","evidence":["env"],"assumesTrue":[],"falsifier":"c"}]"#.utf8)
        #expect(try RecommendationCheck.check(json: missing, results: results).first?.issues == [.missingAssumesTrue])
        #expect(try RecommendationCheck.check(json: empty, results: results).first?.accepted == true)
    }

    @Test func noEvidenceIsRejected() {
        let r = Recommendation(advice: "a", assumption: "b", evidence: [], falsifier: "c")
        #expect(RecommendationCheck.check(r, results: results).issues == [.citesNoEvidence])
    }

    @Test func undeclaredAssumptionIsNotCaught() {
        // Pins a stated limit: the check only sees assumptions the assistant declares in assumesTrue.
        let stale = Recommendation(advice: "Move the offset animation to UIView.animate.",
                                   assumption: "SwiftUI animates from the main thread.",
                                   evidence: ["env"], assumesTrue: [], falsifier: "Count calls by thread.")
        #expect(RecommendationCheck.check(stale, results: results).accepted)
    }

    @Test func needingAnUnsettledClaimIsRejected() {
        let thin = record(total: 4, onMain: 4)   // too few calls: both claims inconclusive
        let r = Recommendation(advice: "a", assumption: "b", evidence: ["threads"],
                               assumesTrue: ["custom-animation-on-main"], falsifier: "c")
        #expect(RecommendationCheck.check(r, results: ClaimCheck.run(on: thin)).issues
                == [.assumesInconclusiveClaim("custom-animation-on-main")])
    }

    @Test func acceptsAReplyWrappedInACodeFence() throws {
        let json = Data("```json\n[{\"advice\":\"a\",\"assumption\":\"b\",\"evidence\":[\"env\"],\"assumesTrue\":[],\"falsifier\":\"c\"}]\n```".utf8)
        let checked = try RecommendationCheck.check(json: json, results: results)
        #expect(checked.map(\.accepted) == [true])
    }

    @Test func aMalformedItemIsNamedByIndex() {
        let json = Data(#"[{"advice":"a","assumption":"b","evidence":["env"],"falsifier":"c"}, 42, {"advice":"x"}]"#.utf8)
        #expect(throws: RecommendationCheckError.malformedItem(1)) {
            try RecommendationCheck.check(json: json, results: results)
        }
    }

    @Test func anItemWithoutAdviceIsReportedNotThrown() throws {
        let json = Data(#"[{"assumption":"b","evidence":["env"],"assumesTrue":[],"falsifier":"c"}]"#.utf8)
        #expect(try RecommendationCheck.check(json: json, results: results).first?.issues == [.emptyAdvice])
    }

    @Test func theDemosHandWrittenReplyChecksAsShown() throws {
        let checked = try RecommendationCheck.check(json: Data(DemoSamples.handWrittenReply.utf8), results: results)
        #expect(checked.map(\.accepted) == [true, false])
        #expect(checked.last?.issues == [.assumesRefutedClaim("custom-animation-on-main")])
    }

    @Test func decodesJSONWithMissingOptionalFields() throws {
        let json = Data(#"[{"advice":"Profile on a device","evidence":["env"]}]"#.utf8)
        let checked = try RecommendationCheck.check(json: json, results: results)
        #expect(checked.count == 1)
        #expect(checked.first?.issues == [.missingAssumption, .missingFalsifier, .missingAssumesTrue])
    }

    @Test func proseInsteadOfJSONThrows() {
        #expect(throws: RecommendationCheckError.notJSONArray) {
            try RecommendationCheck.check(json: Data("Sure! Here are my thoughts".utf8), results: results)
        }
    }

    @Test func supportedClaimDoesNotBlockAdvice() {
        let mac = record(total: 31, onMain: 31, inside: 0)
        let r = Recommendation(advice: "a", assumption: "b", evidence: ["threads"],
                               assumesTrue: ["custom-animation-on-main"], falsifier: "c")
        #expect(RecommendationCheck.check(r, results: ClaimCheck.run(on: mac)).accepted)
    }
}
