import SwiftUI
import UIKit
import AnimationEvidence

@main
struct DemoApp: App {
    private let screen = UserDefaults.standard.string(forKey: "screen") ?? "probe"

    var body: some Scene {
        WindowGroup {
            if screen == "prompt" {
                PromptScreen()
            } else {
                ProbeScreen()
            }
        }
    }
}

/// Runs one probe: animate a dot with `ProbeAnimation`, block the main thread for
/// half a second in the middle, then check the default claims against what was recorded.
@MainActor @Observable
final class ProbeRun {
    enum Phase { case waiting, running, finished }

    static let duration: TimeInterval = 2.0
    static let blockMilliseconds = 500
    /// Counted window inside the block: from 50 ms after it starts to 50 ms before it ends.
    static let windowStart = 50, windowEnd = 450

    private(set) var phase: Phase = .waiting
    private(set) var record: EvidenceRecord?
    private(set) var results: [ClaimResult] = []
    var progress: CGFloat = 0
    private let recorder = CallRecorder()

    func start(fileName: String) async {
        guard phase != .running else { return }
        recorder.reset()
        record = nil
        results = []
        progress = 0
        phase = .running
        try? await Task.sleep(for: .milliseconds(300))
        withAnimation(Animation(ProbeAnimation(duration: Self.duration, recorder: recorder))) { progress = 1 }
        try? await Task.sleep(for: .milliseconds(600))

        let blockStart = ContinuousClock.now
        recorder.markWindow(blockStart.advanced(by: .milliseconds(Self.windowStart))...blockStart.advanced(by: .milliseconds(Self.windowEnd)))
        usleep(useconds_t(Self.blockMilliseconds * 1_000)) // Block the main thread on purpose.

        try? await Task.sleep(for: .milliseconds(1_400))
        let device = UIDevice.current
        #if targetEnvironment(simulator)
        let simulator = true
        #else
        let simulator = false
        #endif
        #if DEBUG
        let configuration = "Debug"
        #else
        let configuration = "Release"
        #endif
        let record = EvidenceRecord(
            environment: ProbeEnvironment(platform: device.systemName, osVersion: device.systemVersion,
                                          deviceModel: Self.modelIdentifier(), isSimulator: simulator,
                                          buildConfiguration: configuration),
            tally: recorder.snapshot(),
            windowSeconds: Double(Self.windowEnd - Self.windowStart) / 1_000)
        self.record = record
        results = ClaimCheck.run(on: record)
        phase = .finished
        save(record, as: fileName)
    }

    /// "iPhone18,1" and so on. On the Simulator, the model being simulated.
    static func modelIdentifier() -> String {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] { return simulated }
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
    }

    /// Writes the record to Documents so a script can read it back from the Simulator.
    private func save(_ record: EvidenceRecord, as fileName: String) {
        guard let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        var lines = results.map { "\($0.claimID)=\($0.verdict.label)" }
        lines.sort()
        do {
            try encoder.encode(record).write(to: dir.appending(path: fileName + ".json"))
            try lines.joined(separator: "\n").write(to: dir.appending(path: fileName + "-verdicts.txt"), atomically: true, encoding: .utf8)
        } catch {
            print("Could not save evidence: \(error)")
        }
    }
}

struct DotTrack: View {
    let progress: CGFloat

    var body: some View {
        GeometryReader { geo in
            let travel = max(0, geo.size.width - 28)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.15)).frame(height: 6)
                Circle().fill(Color.blue).frame(width: 28, height: 28)
                    .offset(x: progress * travel)
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: 36)
    }
}

struct VerdictBadge: View {
    let verdict: Verdict

    var body: some View {
        Text(verdict.label.uppercased())
            .font(.caption.weight(.bold))
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(color.opacity(0.18), in: Capsule())
            .foregroundStyle(color)
    }

    private var color: Color {
        switch verdict {
        case .supported: .green
        case .refuted: .red
        case .inconclusive: .orange
        }
    }
}

struct ProbeScreen: View {
    @State private var run = ProbeRun()

    var body: some View {
        NavigationStack {
            List {
                Section {
                    DotTrack(progress: run.progress)
                    Text("A linear CustomAnimation moves the dot for \(ProbeRun.duration, specifier: "%.1f") s. In the middle, the main thread sleeps for \(ProbeRun.blockMilliseconds) ms. Every animate call records its thread.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if let record = run.record {
                    let t = record.tally
                    Section("Measured on this run") {
                        LabeledContent("Where", value: "\(record.environment.platform) \(record.environment.osVersion), \(record.environment.isSimulator ? "Simulator" : "device"), \(record.environment.buildConfiguration)")
                        LabeledContent("animate calls", value: "\(t.total): \(t.onMain) main, \(t.offMain) off")
                        LabeledContent("While main slept", value: "\(t.insideWindow) (\(t.insideWindowOnMain) on main)")
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Threads seen").font(.subheadline)
                            ForEach(t.threadNames, id: \.self) { Text($0).font(.caption.monospaced()) }
                        }
                    }
                    Section("Beliefs, checked") {
                        ForEach(run.results, id: \.claimID) { result in
                            VStack(alignment: .leading, spacing: 6) {
                                VerdictBadge(verdict: result.verdict)
                                Text(result.statement).font(.subheadline)
                                if case let .inconclusive(reason) = result.verdict {
                                    Text(reason).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                } else {
                    Section { ProgressView("Probing…") }
                }
            }
            .listSectionSpacing(.compact)
            .navigationTitle("Animation evidence")
            .toolbar {
                Button("Run again") { Task { await run.start(fileName: "evidence-probe") } }
                    .disabled(run.phase == .running)
            }
            .task { await run.start(fileName: "evidence-probe") }
        }
    }
}

struct PromptScreen: View {
    @State private var run = ProbeRun()

    var body: some View {
        NavigationStack {
            List {
                if let record = run.record {
                    let checked = (try? RecommendationCheck.check(json: Data(DemoSamples.handWrittenReply.utf8), results: run.results)) ?? []
                    Section("Hand-written reply, checked against this run") {
                        ForEach(Array(checked.enumerated()), id: \.offset) { _, item in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(item.accepted ? "ACCEPTED" : "REJECTED")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(item.accepted ? .green : .red)
                                Text(item.recommendation.advice).font(.subheadline)
                                ForEach(Array(item.issues.enumerated()), id: \.offset) { _, issue in
                                    Text(describe(issue)).font(.caption).foregroundStyle(.red)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                        Text("Written for this demo, not generated by a model. Real model replies are in Demo/Evidence/model-runs.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Section("Prompt built from this run") {
                        Text(EvidencePrompt.make(question: DemoSamples.question,
                                                 record: record, results: run.results))
                            .font(.caption2.monospaced())
                            .textSelection(.enabled)
                    }
                } else {
                    Section {
                        DotTrack(progress: run.progress)
                        ProgressView("Probing before building the prompt…")
                    }
                }
            }
            .navigationTitle("Evidence prompt")
            .task { await run.start(fileName: "evidence-prompt") }
        }
    }

    private func describe(_ issue: RecommendationIssue) -> String {
        switch issue {
        case .emptyAdvice: "No advice given"
        case .missingAssumption: "No assumption stated"
        case .missingFalsifier: "No falsifying experiment"
        case .citesNoEvidence: "Cites no evidence"
        case .missingAssumesTrue: "No assumesTrue field"
        case .unknownEvidence(let id): "Unknown evidence id: \(id)"
        case .unknownClaim(let id): "Unknown claim: \(id)"
        case .assumesRefutedClaim(let id): "Needs a claim this run refuted: \(id)"
        case .assumesInconclusiveClaim(let id): "Needs a claim this run could not settle: \(id)"
        }
    }
}
