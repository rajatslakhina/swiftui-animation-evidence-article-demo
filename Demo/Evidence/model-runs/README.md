# Model runs

Real replies from Claude Opus, used in the article. Each reply came from a fresh Claude Code subagent (Opus model, which carries Claude Code's own system prompt) with no project context and no tools used. The exact wrapper text each subagent received is below, followed by the prompt file's contents. They were collected on 3 December 2026 and are saved exactly as they came back. (The plan was `claude -p` on the Mac, but its sign-in had expired, so subagents were used instead.)

| Folder | Prompt | Runs | What happened |
| --- | --- | --- | --- |
| `bare/` | The question alone, plus "which thread does SwiftUI call `animate` on, and does it keep calling it while the main thread is blocked?" | 3 | All 3 said `animate` runs on the main thread and stops while the main thread is blocked, and all 3 recommended the UIView switch if the dot must stay smooth during main-thread work. Both beliefs were refuted by every Simulator run in `Demo/Evidence`. |
| `evidence-prompt-v1/` | `EvidencePrompt` output for one Simulator record (a Debug prompt-screen run from an earlier batch on the same build, saved as `evidence-prompt-v2/source-evidence.json`; its file is identical to `Demo/Evidence/Debug/evidence-prompt-run1.json`), with the field then called `reliesOn` | 3 | All 3 advised against the switch for the reason given and said a device run was still needed. But they listed the **refuted** claims in `reliesOn`, meaning "this advice builds on that claim being false". The check read the field as "needs this to be true" and would have rejected good advice. |
| `evidence-prompt-v2/` | The same prompt with the field renamed `assumesTrue` and defined as "must be TRUE for the advice to hold" | 3 | All 3 advised against the switch for the reason given, kept `assumesTrue` empty, and passed the check. `CommittedModelRunTests` re-checks these files. |

Two things to take from this:

- The evidence prompt changed the answer, and the check did not: a prose reply like the ones in `bare/` is not JSON, so the check only throws `notJSONArray`. The evidence prompt differs from the bare one in four ways (the measured facts, the claim verdicts computed from them, an instruction not to answer from memory, and the JSON contract), and it drops the direct thread question. No ablation was run, so which of them did the work is open.
- A field's name and definition in a prompt contract are an interface. `reliesOn` and its "every claim the advice depends on" definition were ambiguous, and the model resolved them differently from the code. v2 changed the name, the definition and added "do not list a claim the advice builds on being false", so which change mattered is not isolated.

Three runs per prompt is a small sample. Treat this as a demonstration, not a benchmark.

## Wrapper text

Bare runs: the subagent received this line, a blank line, then `bare/prompt.txt`:

```text
Answer the question below from your own knowledge. Do not use any tools (no web search, no file reads, no shell). Reply with only your answer text, nothing else.
```

Evidence-prompt runs (v1 and v2): this line, a blank line, then that folder's `prompt.txt`:

```text
Do not use any tools (no web search, no file reads, no shell). Follow the instructions below exactly and reply with only what they ask for.
```
