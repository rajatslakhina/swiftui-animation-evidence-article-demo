import Foundation

/// Builds a prompt that hands a coding assistant measured facts instead of asking it to remember.
///
/// The prompt asks for JSON so that `RecommendationCheck` can reject advice that
/// cites no evidence, names no assumption, gives no falsifying experiment, or declares
/// in `assumesTrue` that it needs a claim this run refuted or could not settle.
/// Reliance it does not declare is not caught.
public enum EvidencePrompt {
    public static func make(question: String, record: EvidenceRecord, results: [ClaimResult]) -> String {
        let env = record.environment
        let tally = record.tally
        var lines: [String] = []
        lines.append("You are helping an iOS team decide how to structure animation-heavy SwiftUI code.")
        lines.append("Do not rely on what you remember about how SwiftUI or UIKit work internally. Use only the evidence below, and say when it is not enough.")
        lines.append("")
        lines.append("[env] \(env.platform) \(env.osVersion), \(env.deviceModel), \(env.isSimulator ? "Simulator" : "device"), \(env.buildConfiguration) build.")
        let capNote = tally.threadNames.count >= CallRecorder.maxThreadNames
            ? " (the list stops at \(CallRecorder.maxThreadNames) names, so there may be more)" : ""
        lines.append("[threads] A CustomAnimation's animate(value:time:context:) was called \(tally.total) times: \(tally.onMain) on the main thread, \(tally.offMain) off it. Thread names seen: \(tally.threadNames.joined(separator: ", "))\(capNote).")
        if tally.windowMarked {
            lines.append("[window] With the main thread blocked, in a \(format(record.windowSeconds)) s window inside the block: \(tally.insideWindow) calls, \(tally.insideWindowOnMain) on the main thread.")
        } else {
            lines.append("[window] No blocked-main-thread window was measured in this run.")
        }
        if tally.dropped > 0 {
            lines.append("Note: \(tally.dropped) calls were not stored (recorder full), so counts are lower bounds.")
        }
        lines.append("")
        lines.append("Claims checked against this run:")
        for result in results {
            lines.append("- \(result.claimID): \(result.verdict.label). \(result.statement)")
        }
        lines.append("")
        lines.append("Question: \(question)")
        lines.append("")
        lines.append("""
        Reply with only a JSON array. Each item: {"advice": string, "assumption": string, \
        "evidence": [ids from env, threads, window], "assumesTrue": [claim ids, may be empty], \
        "falsifier": string}. "assumption" is the belief the advice depends on. \
        "falsifier" is an experiment that would show the advice is wrong. \
        "assumesTrue" lists every claim above that must be TRUE for the advice to hold, \
        whatever this run found. Do not list a claim the advice builds on being false.
        """)
        return lines.joined(separator: "\n")
    }

    static func format(_ seconds: Double) -> String {
        String(format: "%.2f", seconds)
    }
}
