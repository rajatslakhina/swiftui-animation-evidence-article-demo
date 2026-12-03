import Foundation
import Testing
@testable import AnimationEvidence

/// Re-checks the evidence the README and article quote, straight from the committed files.
@Suite("Committed evidence")
struct CommittedEvidenceTests {
    static let evidenceRoot = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "Demo/Evidence")

    static func records(in configuration: String) throws -> [(name: String, record: EvidenceRecord)] {
        let dir = evidenceRoot.appending(path: configuration)
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        return try files.map { ($0.lastPathComponent, try JSONDecoder().decode(EvidenceRecord.self, from: Data(contentsOf: $0))) }
    }

    @Test(arguments: ["Debug", "Release"])
    func everyCommittedRunRefutesBothClaims(configuration: String) throws {
        let runs = try Self.records(in: configuration)
        #expect(runs.count == 10)   // 5 runs of each of the 2 screens
        for run in runs {
            #expect(run.record.environment.buildConfiguration == configuration, "\(run.name)")
            let verdicts = ClaimCheck.run(on: run.record).map(\.verdict)
            #expect(verdicts == [.refuted, .refuted], "\(run.name)")
        }
    }

    struct ReadmeRow: Sendable, CustomTestStringConvertible {
        let screen: String
        let configuration: String
        let totals: Set<Int>
        let onMain: Set<Int>
        let offMain: Set<Int>
        var testDescription: String { "\(screen) \(configuration)" }
    }

    static let readmeRows: [ReadmeRow] = [
        ReadmeRow(screen: "probe", configuration: "Debug", totals: [163], onMain: [43, 44], offMain: [119, 120]),
        ReadmeRow(screen: "probe", configuration: "Release", totals: [161, 163], onMain: [44], offMain: [117, 119]),
        ReadmeRow(screen: "prompt", configuration: "Debug", totals: [121], onMain: [2], offMain: [119]),
        ReadmeRow(screen: "prompt", configuration: "Release", totals: [121], onMain: [2], offMain: [119]),
    ]

    /// Pins each row of the README table: the sets of totals, main and off-main counts per screen and build.
    @Test(arguments: readmeRows)
    func readmeTableRow(row: ReadmeRow) throws {
        let tallies: [CallTally] = try Self.records(in: row.configuration)
            .filter { $0.name.hasPrefix("evidence-\(row.screen)-") }
            .map { $0.record.tally }
        let totals = Set(tallies.map { $0.total })
        let onMain = Set(tallies.map { $0.onMain })
        let offMain = Set(tallies.map { $0.offMain })
        #expect(tallies.count == 5)
        #expect(totals == row.totals)
        #expect(onMain == row.onMain)
        #expect(offMain == row.offMain)
    }

    /// Pins the numbers the README table, article, diagram and post quote, so they cannot drift.
    @Test func publishedNumbersMatchTheCommittedRuns() throws {
        let all = try Self.records(in: "Debug") + Self.records(in: "Release")
        let probe = all.filter { $0.name.hasPrefix("evidence-probe-") }.map(\.record.tally)
        let prompt = all.filter { $0.name.hasPrefix("evidence-prompt-") }.map(\.record.tally)
        #expect(probe.count == 10 && prompt.count == 10)
        let every = probe + prompt
        let probeOK = probe.allSatisfy { (161...163).contains($0.total) && (43...44).contains($0.onMain) }
        let promptOK = prompt.allSatisfy { $0.total == 121 && $0.onMain == 2 }
        let offMainOK = every.allSatisfy { (117...120).contains($0.offMain) }
        let windowOK = every.allSatisfy { $0.insideWindow == 24 && $0.insideWindowOnMain == 0 && $0.dropped == 0 }
        let threadsOK = every.allSatisfy { $0.threadNames == ["com.apple.SwiftUI.AsyncRenderer", "main"] }
        #expect(probeOK)
        #expect(promptOK)
        #expect(offMainOK)
        #expect(windowOK)
        #expect(threadsOK)
    }
}
