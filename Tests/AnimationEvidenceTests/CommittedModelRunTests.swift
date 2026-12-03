import Foundation
import Testing
@testable import AnimationEvidence

/// Re-checks the real model replies the article quotes (Demo/Evidence/model-runs).
@Suite("Committed model runs")
struct CommittedModelRunTests {
    static let runs = CommittedEvidenceTests.evidenceRoot.appending(path: "model-runs")

    static func sourceRecord() throws -> EvidenceRecord {
        // A copy of the Simulator record the prompt was built from, kept next to the replies
        // so later Simulator runs cannot change it.
        let url = runs.appending(path: "evidence-prompt-v2/source-evidence.json")
        return try JSONDecoder().decode(EvidenceRecord.self, from: Data(contentsOf: url))
    }

    @Test func theCommittedPromptIsExactlyWhatTheLibraryBuilds() throws {
        let record = try Self.sourceRecord()
        let built = EvidencePrompt.make(question: DemoSamples.question, record: record, results: ClaimCheck.run(on: record))
        let committed = try String(contentsOf: Self.runs.appending(path: "evidence-prompt-v2/prompt.txt"), encoding: .utf8)
        #expect(built == committed.trimmingCharacters(in: .newlines))
    }

    @Test(arguments: 1...3)
    func everyV2ReplyPassesTheCheck(run: Int) throws {
        let record = try Self.sourceRecord()
        let reply = try Data(contentsOf: Self.runs.appending(path: "evidence-prompt-v2/reply-\(run).json"))
        let checked = try RecommendationCheck.check(json: reply, results: ClaimCheck.run(on: record))
        #expect(!checked.isEmpty)
        let rejected = checked.filter { !$0.accepted }.map(\.issues)
        #expect(rejected.isEmpty, "\(rejected)")
    }

    @Test(arguments: 1...3)
    func aProseReplyIsNotJSONSoTheCheckCannotJudgeIt(run: Int) throws {
        let record = try Self.sourceRecord()
        let reply = try Data(contentsOf: Self.runs.appending(path: "bare/reply-\(run).md"))
        #expect(throws: RecommendationCheckError.notJSONArray) {
            try RecommendationCheck.check(json: reply, results: ClaimCheck.run(on: record))
        }
    }

    /// The article says the v1 field name (`reliesOn`) would have made the check reject good advice.
    /// Reading v1's `reliesOn` as the check's "must be true" field shows exactly that: each reply's
    /// first item, which advises against the switch, is rejected for needing a refuted claim.
    @Test(arguments: 1...3)
    func v1RepliesWouldHaveBeenRejectedUnderTheOldFieldName(run: Int) throws {
        let record = try Self.sourceRecord()
        let raw = try String(contentsOf: Self.runs.appending(path: "evidence-prompt-v1/reply-\(run).json"), encoding: .utf8)
        let asAssumes = Data(raw.replacingOccurrences(of: "\"reliesOn\"", with: "\"assumesTrue\"").utf8)
        let checked = try RecommendationCheck.check(json: asAssumes, results: ClaimCheck.run(on: record))
        let first = try #require(checked.first)
        #expect(first.recommendation.advice.hasPrefix("Don't") || first.recommendation.advice.hasPrefix("No,"))
        #expect(first.issues.contains(.assumesRefutedClaim("custom-animation-on-main")))
    }

    /// Raw v1 replies use the old `reliesOn` key, so under the current contract every item is flagged.
    @Test(arguments: 1...3)
    func rawV1RepliesAreFlaggedForTheMissingField(run: Int) throws {
        let record = try Self.sourceRecord()
        let reply = try Data(contentsOf: Self.runs.appending(path: "evidence-prompt-v1/reply-\(run).json"))
        let checked = try RecommendationCheck.check(json: reply, results: ClaimCheck.run(on: record))
        let flagged = checked.filter { $0.issues.contains(.missingAssumesTrue) }
        #expect(!checked.isEmpty)
        #expect(flagged.count == checked.count)
    }
}
