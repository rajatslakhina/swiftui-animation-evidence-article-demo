import Foundation

/// Where and how a probe ran. Fill it in from the running app, never from memory.
public struct ProbeEnvironment: Sendable, Equatable, Codable {
    public var platform: String
    public var osVersion: String
    /// Hardware model identifier, such as "iPhone18,1". On the Simulator, the simulated model.
    public var deviceModel: String
    public var isSimulator: Bool
    public var buildConfiguration: String

    public init(platform: String, osVersion: String, deviceModel: String, isSimulator: Bool, buildConfiguration: String) {
        self.platform = platform
        self.osVersion = osVersion
        self.deviceModel = deviceModel
        self.isSimulator = isSimulator
        self.buildConfiguration = buildConfiguration
    }
}

/// One probe run: what was measured, where, and how long the main thread was blocked.
public struct EvidenceRecord: Sendable, Equatable, Codable {
    public var environment: ProbeEnvironment
    public var tally: CallTally
    /// Length of the counted window inside the main-thread block, in seconds.
    public var windowSeconds: Double

    public init(environment: ProbeEnvironment, tally: CallTally, windowSeconds: Double) {
        self.environment = environment
        self.tally = tally
        self.windowSeconds = windowSeconds
    }

    /// Ids a recommendation can cite as evidence.
    public static let evidenceIDs: Set<String> = ["env", "threads", "window"]
}

public enum Verdict: Sendable, Equatable {
    case supported
    case refuted
    case inconclusive(String)

    public var label: String {
        switch self {
        case .supported: "supported"
        case .refuted: "refuted"
        case .inconclusive: "inconclusive"
        }
    }
}

/// A belief about the UI stack, stated so that a probe run can support or refute it.
public struct Claim: Sendable, Identifiable {
    public let id: String
    public let statement: String
    /// What the probe would show if the claim were false.
    public let falsifier: String
    public let evaluate: @Sendable (EvidenceRecord) -> Verdict

    public init(id: String, statement: String, falsifier: String,
                evaluate: @escaping @Sendable (EvidenceRecord) -> Verdict) {
        self.id = id
        self.statement = statement
        self.falsifier = falsifier
        self.evaluate = evaluate
    }
}

extension Claim {
    /// Fewest `animate` calls before the thread claim is judged.
    public static let minimumCalls = 10
    /// Fewest calls inside the blocked window before the blocking claim is refuted.
    public static let minimumCallsInWindow = 5

    /// "SwiftUI calls a custom animation on the main thread."
    /// Supported when every call was on the main thread, refuted when at least half were off it.
    public static let customAnimationOnMain = Claim(
        id: "custom-animation-on-main",
        statement: "SwiftUI calls a CustomAnimation's animate(value:time:context:) on the main thread.",
        falsifier: "At least half of the recorded animate calls come from a thread other than main."
    ) { record in
        let tally = record.tally
        guard tally.total >= minimumCalls else {
            return .inconclusive("only \(tally.total) calls; need \(minimumCalls)")
        }
        if tally.offMain == 0 { return .supported }
        if tally.offMain * 2 >= tally.total { return .refuted }
        return .inconclusive("mixed: \(tally.onMain) on main, \(tally.offMain) off main")
    }

    /// "Blocking the main thread stops a SwiftUI animation's per-frame work."
    /// About the `animate` callback only; it says nothing about pixels on screen.
    /// Judged only when the animation demonstrably ran across the window: enough calls
    /// overall and at least one after the window ended. Otherwise a probe that never
    /// ran, or an animation that finished early, would look like support.
    public static let blockedMainStopsAnimation = Claim(
        id: "blocked-main-stops-animation",
        statement: "While the main thread is blocked, SwiftUI stops calling a running custom animation.",
        falsifier: "The animation keeps being called inside the window while the main thread sleeps."
    ) { record in
        let tally = record.tally
        guard tally.windowMarked else { return .inconclusive("no blocked window was marked") }
        guard tally.total >= minimumCalls else {
            return .inconclusive("only \(tally.total) calls; need \(minimumCalls)")
        }
        guard tally.afterWindow > 0 else {
            return .inconclusive("no calls after the window, so the animation may have ended before it")
        }
        let offMainInside = tally.insideWindow - tally.insideWindowOnMain
        if tally.insideWindow == 0 { return .supported }
        if offMainInside >= minimumCallsInWindow { return .refuted }
        return .inconclusive("\(tally.insideWindow) calls inside the window; need \(minimumCallsInWindow) off main")
    }

    /// The two beliefs the demo tests.
    public static let defaults: [Claim] = [customAnimationOnMain, blockedMainStopsAnimation]
}

public struct ClaimResult: Sendable, Equatable {
    public let claimID: String
    public let statement: String
    public let verdict: Verdict
}

public enum ClaimCheck {
    public static func run(_ claims: [Claim] = Claim.defaults, on record: EvidenceRecord) -> [ClaimResult] {
        claims.map { ClaimResult(claimID: $0.id, statement: $0.statement, verdict: $0.evaluate(record)) }
    }
}
