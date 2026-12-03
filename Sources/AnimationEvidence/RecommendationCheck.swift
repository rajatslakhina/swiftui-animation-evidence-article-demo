import Foundation

/// One piece of advice from the assistant, in the shape `EvidencePrompt` asks for.
public struct Recommendation: Sendable, Equatable, Codable {
    public var advice: String
    public var assumption: String
    public var evidence: [String]
    /// Claims that must be true for the advice to hold. `nil` means the reply left the field out,
    /// which the check treats as an issue: an empty list is a statement, a missing key is not.
    public var assumesTrue: [String]?
    public var falsifier: String

    public init(advice: String, assumption: String, evidence: [String], assumesTrue: [String]? = [], falsifier: String) {
        self.advice = advice
        self.assumption = assumption
        self.evidence = evidence
        self.assumesTrue = assumesTrue
        self.falsifier = falsifier
    }

    enum CodingKeys: String, CodingKey { case advice, assumption, evidence, assumesTrue, falsifier }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        advice = try c.decodeIfPresent(String.self, forKey: .advice) ?? ""
        assumption = try c.decodeIfPresent(String.self, forKey: .assumption) ?? ""
        evidence = try c.decodeIfPresent([String].self, forKey: .evidence) ?? []
        assumesTrue = try c.decodeIfPresent([String].self, forKey: .assumesTrue)
        falsifier = try c.decodeIfPresent(String.self, forKey: .falsifier) ?? ""
    }
}

public enum RecommendationIssue: Sendable, Equatable {
    case emptyAdvice
    case missingAssumption
    case missingFalsifier
    case citesNoEvidence
    /// The reply has no `assumesTrue` field at all, for example a reply written to an older or renamed contract.
    case missingAssumesTrue
    case unknownEvidence(String)
    case unknownClaim(String)
    case assumesRefutedClaim(String)
    /// The run could not settle this claim, so advice that needs it to be true has nothing under it yet.
    case assumesInconclusiveClaim(String)
}

public struct CheckedRecommendation: Sendable, Equatable {
    public let recommendation: Recommendation
    public let issues: [RecommendationIssue]
    public var accepted: Bool { issues.isEmpty }
}

public enum RecommendationCheckError: Error, Equatable {
    /// The reply, after removing a surrounding ``` fence, is not a JSON array.
    case notJSONArray
    /// Item `index` (0-based) is not an object with the expected field types.
    case malformedItem(Int)
}

/// Checks the form of each recommendation against one probe run.
///
/// What it catches: missing advice, assumption or falsifier; no evidence cited; a missing
/// `assumesTrue` field (an empty list is fine, a missing key is not); ids
/// that do not exist; and advice that *declares* (in `assumesTrue`) that it needs a
/// claim to be true when this run refuted it or could not settle it.
///
/// The field says "must be true" on purpose. An earlier version called it `reliesOn`
/// ("every claim the advice depends on"), and a model filled it with the refuted claims
/// its advice was built on, which made the check reject good advice. See
/// Demo/Evidence/model-runs/README.md.
///
/// What it does not catch: reliance the assistant does not declare, and citations that
/// are present but irrelevant (any advice can cite `env`). It cannot tell good advice
/// from bad. A person still reads what passes.
public enum RecommendationCheck {
    public static func check(json: Data, results: [ClaimResult]) throws -> [CheckedRecommendation] {
        let body = stripFence(String(decoding: json, as: UTF8.self))
        guard let array = (try? JSONSerialization.jsonObject(with: Data(body.utf8))) as? [Any] else {
            throw RecommendationCheckError.notJSONArray
        }
        var checked: [CheckedRecommendation] = []
        for (index, item) in array.enumerated() {
            guard item is [String: Any],
                  let data = try? JSONSerialization.data(withJSONObject: item),
                  let rec = try? JSONDecoder().decode(Recommendation.self, from: data) else {
                throw RecommendationCheckError.malformedItem(index)
            }
            checked.append(check(rec, results: results))
        }
        return checked
    }

    public static func check(_ rec: Recommendation, results: [ClaimResult]) -> CheckedRecommendation {
        var issues: [RecommendationIssue] = []
        if isBlank(rec.advice) { issues.append(.emptyAdvice) }
        if isBlank(rec.assumption) { issues.append(.missingAssumption) }
        if isBlank(rec.falsifier) { issues.append(.missingFalsifier) }
        if rec.evidence.isEmpty { issues.append(.citesNoEvidence) }
        if rec.assumesTrue == nil { issues.append(.missingAssumesTrue) }
        for id in rec.evidence where !EvidenceRecord.evidenceIDs.contains(id) {
            issues.append(.unknownEvidence(id))
        }
        let byID = Dictionary(results.map { ($0.claimID, $0.verdict) }, uniquingKeysWith: { first, _ in first })
        for id in rec.assumesTrue ?? [] {
            switch byID[id] {
            case nil: issues.append(.unknownClaim(id))
            case .refuted?: issues.append(.assumesRefutedClaim(id))
            case .inconclusive?: issues.append(.assumesInconclusiveClaim(id))
            case .supported?: break
            }
        }
        return CheckedRecommendation(recommendation: rec, issues: issues)
    }

    /// Removes one surrounding Markdown code fence (``` or ```json), which models often add.
    static func stripFence(_ text: String) -> String {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard s.hasPrefix("```") else { return s }
        if let firstNewline = s.firstIndex(of: "\n") {
            s = String(s[s.index(after: firstNewline)...])
        } else {
            return s
        }
        if s.hasSuffix("```") { s = String(s.dropLast(3)) }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func isBlank(_ s: String) -> Bool {
        s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
