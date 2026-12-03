# AnimationEvidence

**Measure where SwiftUI runs your animation instead of remembering it, then make your coding assistant answer from the measurement.**

Article: [My Coding Agent Said SwiftUI Animates on the Main Thread. I Measured. On iOS, Mostly It Doesn't.](https://medium.com/@er.rajatlakhina/my-coding-agent-said-swiftui-animates-on-the-main-thread-i-measured-on-ios-mostly-it-doesnt-2ce2e9071763)

![Header: "My agent said 'main thread.' I measured it." A main-thread row asleep for 500 ms above a SwiftUI.AsyncRenderer row with 24 tick marks: 24 animate calls in a 0.4 s window while the main thread slept](docs/header.png)

![The probe screen on an iOS 27.2 Simulator: 163 animate calls, 43 on the main thread and 120 off it, 24 while the main thread slept (0 on main), and both beliefs marked refuted](Demo/Screenshots/probe.png)

"Many developers have viewed SwiftUI as an abstraction layer sitting on top of UIKit and AppKit," as [Fatbobman](https://fatbobman.com/en/weekly/issue-163/) puts it, and it is easy to assume that means animation runs on the main thread every frame. [Mihaela Mihaljević Jakić traced it](https://appleuiinsider.com/issues/how-an-animation-gets-to-the-screen/): on iPhone and iPad, SwiftUI works out animation values on its own `com.apple.SwiftUI.AsyncRenderer` thread; on the Mac, in her runs, it uses the main thread.

I asked three fresh Claude (Opus) subagents in Claude Code, with no tools, where SwiftUI calls a `CustomAnimation`. All three said the main thread, and that the calls stop while the main thread is blocked. This repo measures both beliefs and turns the measurement into a prompt.

- **`ProbeAnimation`**: a linear `CustomAnimation` whose `animate(value:time:context:)` records the thread of every call. It observes; it does not change where SwiftUI runs it.
- **`CallRecorder`**: a `Mutex`-guarded, bounded recorder. Calls past capacity are counted in `dropped`, so counts become lower bounds instead of silently wrong. It also counts calls inside and after a marked window, such as a deliberate main-thread block.
- **`Claim` and `ClaimCheck`**: two beliefs written so one run can support or refute them, with explicit thresholds and an `inconclusive` verdict instead of a forced answer.
- **`EvidencePrompt`**: gives an assistant the measured facts with ids (`env`, `threads`, `window`) and asks for JSON advice that names its assumption, the evidence it cites, the claims it needs to be true (`assumesTrue`), and a falsifying experiment.
- **`RecommendationCheck`**: rejects advice with no assumption, falsifier or evidence, a missing `assumesTrue` field, unknown ids, or a declared need for a claim the run refuted or could not settle.

![Diagram: the old "main thread every frame" picture beside the measured one: 117 to 120 calls per run on com.apple.SwiftUI.AsyncRenderer, 2 or 43–44 on main depending on the screen, 24 calls while main slept; and Mihaela's Mac runs, all on the main thread](docs/diagram.png)

## What the Simulator runs showed

iPhone 18 Pro Simulator (model `iPhone19,2`), iOS 27.2, Xcode 27.2. The app animates a dot's `offset` for 2.0 s with `ProbeAnimation`, blocks the main thread for 500 ms in the middle, and counts calls in a 0.40 s window inside that block. Each screen ran 5 times per build configuration on a fresh Simulator device.

| Screen | Build | `animate` calls per run | On main | Off main (all `com.apple.SwiftUI.AsyncRenderer`) | Calls in the window while main slept |
| --- | --- | --- | --- | --- | --- |
| Probe | Debug | 163 (all 5 runs) | 43–44 | 119–120 | 24 |
| Probe | Release | 161–163 | 44 | 117–119 | 24 |
| Prompt | Debug | 121 (all 5 runs) | 2 | 119 | 24 |
| Prompt | Release | 121 (all 5 runs) | 2 | 119 | 24 |

None of the window's calls were on the main thread, which is a sanity check rather than a finding: main was asleep. Both beliefs were **refuted** in all 20 runs. The records are in [`Demo/Evidence/Debug`](Demo/Evidence/Debug) and [`Demo/Evidence/Release`](Demo/Evidence/Release), and `CommittedEvidenceTests` re-checks every one.

About 120 off-main calls in 2 s, and 24 in 0.4 s, is roughly 60 a second: the pace of a 60 Hz Simulator display. That is also why runs repeat so closely.

The two screens run the same probe and differ only in the views around it, yet the probe screen sees about 42 more calls on the main thread. Mihaela traced her main-thread calls to a main-thread render pass that made 1 to 4 calls per animation (2 for offset, matching the prompt screen). The probe screen's extra 41 or 42 are unexplained; I have not traced them. The count depends on the screen around the animation, so measure in yours.

```swift
let recorder = CallRecorder()
withAnimation(Animation(ProbeAnimation(duration: 2.0, recorder: recorder))) {
    progress = 1
}
// mid-animation, just before blocking the main thread for 500 ms on purpose:
let blockStart = ContinuousClock.now
recorder.markWindow(blockStart.advanced(by: .milliseconds(50))...blockStart.advanced(by: .milliseconds(450)))
// (without a marked window, the blocking claim comes back inconclusive)
// after the animation ends:
let record = EvidenceRecord(environment: env, tally: recorder.snapshot(), windowSeconds: 0.4)
let results = ClaimCheck.run(on: record)   // on iOS 27.2 Simulator: both claims refuted
```

## What the model runs showed

[`Demo/Evidence/model-runs`](Demo/Evidence/model-runs) has every reply, unedited. In short:

- **Bare question, 3 runs:** the question quotes the teammate's premise, so it also asks directly. All 3 said `animate` runs on the main thread and stops while it is blocked.
- **Evidence prompt, 3 runs:** all 3 advised against the UIView switch for the reason given, and flagged that call counts don't prove smooth pixels. The prompt adds the measured facts, the claim verdicts computed from them, an instruction not to answer from memory, and a JSON contract; I did not test which part changed the answer.
- **What broke:** my first prompt called the field `reliesOn` ("every claim the advice depends on"). In all 3 runs, the model listed the *refuted* claims its advice was built on, and the check would have rejected good advice. The field is now `assumesTrue`, defined as "must be TRUE for the advice to hold", and all 3 new replies pass (`CommittedModelRunTests`). All three left `assumesTrue` empty, so the only rejection the demo shows is a hand-written one.

```swift
let prompt = EvidencePrompt.make(question: question, record: record, results: results)
// send `prompt` to your assistant, then:
let checked = try RecommendationCheck.check(json: replyData, results: results)
for item in checked where !item.accepted {
    print(item.recommendation.advice, item.issues)   // e.g. [.assumesRefutedClaim("custom-animation-on-main")]
}
```

![The prompt screen: a hand-written reply, not model output, with one accepted and one rejected recommendation, and the evidence prompt built from the run](Demo/Screenshots/prompt.png)

## How to run it

1. Clone the repo and open `Demo.xcodeproj` in Xcode (27.2 used here; the package needs iOS 18 / macOS 15 for `Mutex`).
2. Pick any iPhone Simulator and press Run. The probe starts on launch and takes about 3 s. Use **Run again** to repeat it.
3. For the prompt screen, enable the `-screen prompt` launch argument already in the scheme (Product › Scheme › Edit Scheme › Run › Arguments).
4. On a real device, choose your team under Signing & Capabilities first; the project ships without one.

Headless: `RUNS=5 bash Scripts/simulator-run.sh Debug` (or `Release`) creates a fresh Simulator device, builds, runs each screen `RUNS` times, writes the evidence JSON to `build/evidence/<config>/` and screenshots (Debug only) to `build/screenshots/`, and deletes the device. Running Debug and then Release keeps both evidence sets and the screenshots: each run deletes the shared `build/DerivedData` and clears only its own evidence folder. It never touches the committed evidence, which the tests pin; to regenerate that set on purpose, add `OUT=Demo/Evidence/<config> SHOTS=Demo/Screenshots` (and expect to update the README and the pinned numbers).

Library only: `swift build -Xswiftc -warnings-as-errors && swift test`.

## Questions you might have

**Is this just a Simulator artifact?** Possibly for the counts, not for the shape. On Mihaela's real iPhone 17 Pro Max, 76 of 78 offset calls to a custom animation were off the main thread, and 32 calls landed inside a main-thread block, none on main. Her iPhone and iPad Simulators matched the devices' render mechanism in all 20 of her SwiftUI cases, and their counts tracked the real iPhone's (both Simulators ran at 60 Hz), except for offset. Measure on a device before you quote a number.

**Does an off-main callback mean the dot stays smooth?** Calls are not pixels, and this repo measures calls. In Mihaela's device recordings, the SwiftUI dot kept its speed with the main thread blocked and froze when SwiftUI's own thread was stopped.

**Does it cover `Animatable`, Swift Charts, `Canvas` or `TimelineView`?** No. A custom `Animatable` view can run its `body` every frame, which is your view code. This probe covers one built-in attribute (`offset`) driven by a `CustomAnimation`, the same approach Mihaela used to see threads.

**Does it hold on older iOS (26, 18)?** Not measured here; only iOS 27.2 runtimes were installed. The package needs iOS 18 or later for `Mutex`, so iOS 17 would need the lock swapped out. If you run it on an older OS, please open an issue with the JSON.

**Does this make SwiftUI faster than UIKit?** It says nothing about speed. Frame cost needs Instruments on a device.

**Why not just use Instruments?** Use it. The probe turns one answer into a record that a test, a CI job or a prompt can read.

**How do I use it on my own code?** In a debug build, swap `ProbeAnimation` into one real animation in the screen you care about, run it on the OS versions you ship, and save the `EvidenceRecord`. Feed it to `EvidencePrompt` when you ask an assistant about that screen. `ProbeAnimation` is linear, so it replaces your curve while it runs: it tells you where that screen runs a custom animation's callback, not how your `.spring` or `.easeInOut` behaves.

**What does the check not guarantee?** It checks the form of advice against two claims from one run. It only sees assumptions the assistant *declares* in `assumesTrue`; an undeclared one passes (a test pins this). A reply that leaves the `assumesTrue` key out entirely, such as one written to the old `reliesOn` contract, is flagged rather than read as "declares nothing". Any advice can cite `env`. It cannot tell good advice from bad, and it was not what changed the model's answer: the prompt was.

**You put the verdicts in the prompt. Of course it agreed?** Agreeing is the low bar. What the prompt bought was advice that cites evidence ids and names a falsifier you can run. A version with the facts but no verdicts is the obvious next test, and it has not been run.

**What does it cost?** One package, about 3 s per run, and a prompt a few hundred tokens longer.

**What about the Mac?** The demo is iOS only. Mihaela measured every custom-animation call on the main thread on macOS 27.0.1, so if you share SwiftUI code with a Mac app, probe it there too.

## Limits

- Simulator only, one simulated device (iPhone 18 Pro) and one OS (iOS 27.2). No real device run yet: the runs are scripted end to end with `simctl`, which drives Simulators only.
- One property (`offset`), one curve (linear), one 500 ms block, 5 runs per screen and configuration.
- The recorder reads `Thread.isMainThread` and the pthread name on every call. That is small but not free, and thread names are Apple's and can change.
- The blocking claim is about the `animate` callback only, and is judged only when the animation was still running after the window.
- Model runs: 3 per prompt, through Claude Code subagents (Opus) with no tools. A demonstration, not a benchmark.

## Verification status

Library: at the release commit, clean `swift build -Xswiftc -warnings-as-errors` and `swift test` (51 tests in 7 suites) with Xcode 27.2 / Swift 6.4.2. Simulator: the 20 committed runs (`RUNS=5`, Debug and Release, fresh iPhone 18 Pro / iOS 27.2 devices, deleted afterwards) were made with the same probe, recorder, claims and app probe logic as this commit, by an earlier version of `Scripts/simulator-run.sh` that wrote straight to `Demo/Evidence/<config>`. Changes since then (a `missingAssumesTrue` issue and its demo label, a thread-list note in the prompt, tests, CI, docs, and the script's output location, DerivedData path and runtime selection) were run again on fresh devices with `RUNS=1` in Debug and Release: both screens ran, the numbers fell inside the committed ranges (163 / 44 and 121 / 2, 24 in the window), and the committed evidence was left unchanged. CI: [run 47075835936](https://github.com/rajatslakhina/swiftui-animation-evidence-article-demo/actions/runs/47075835936) passed all three jobs (library build and tests; Simulator demo in Debug and in Release) at commit f10c8d2 on GitHub's `macos-26` runner. CI records the probe on the runner's Xcode and runtime but does not assert the verdicts, because the answer depends on the OS version; the library tests re-check the committed evidence instead.

## Sources

- Mihaela Mihaljević Jakić, [“How an Animation Gets to the Screen”](https://appleuiinsider.com/issues/how-an-animation-gets-to-the-screen/), Apple UI Insider issue 3 (corrected 25 November 2026)
- [Fatbobman’s Swift Weekly #163](https://fatbobman.com/en/weekly/issue-163/), which pointed to it
- Apple, [WWDC23 “Explore SwiftUI animation”](https://developer.apple.com/videos/play/wwdc2023/10156/), [WWDC25 “Explore concurrency in SwiftUI”](https://developer.apple.com/videos/play/wwdc2025/266/) and [`CustomAnimation`](https://developer.apple.com/documentation/swiftui/customanimation)

## License

MIT. See [LICENSE](LICENSE).
