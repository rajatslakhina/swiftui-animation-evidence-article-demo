Your teammate is basically right. Whether to switch depends on why you care.

**Direct answer:** On iOS, SwiftUI calls a `CustomAnimation`'s `animate(value:time:context:)` on the main thread. It runs once per frame as part of SwiftUI's update and render pass, which a display link on the main run loop drives. When the main thread is blocked, SwiftUI stops calling it. The animation freezes for as long as the block lasts, then jumps ahead, because `time` is wall-clock elapsed time. SwiftUI has no off-main path that keeps a `CustomAnimation` going. Apple's docs don't spell this out, but you can see it in practice and in the API design: the method takes a `context` you can change and returns a value each frame, so it can't be handed to the render server ahead of time.

**Should we switch?**
- **Yes, if the dot has to keep moving while the main thread is busy.** A loading or "working" indicator shown during heavy main-thread work, parsing or layout is the typical case. `UIView.animate` and spring animations become Core Animation animations. Once they're committed, the render server runs them in a separate process, so they keep going smoothly even when the main thread stalls.
- **The cost:** you lose the per-frame Swift logic. Your curve has to fit a CA timing function, a spring (`UIView.animate(springDuration:bounce:)` or `CASpringAnimation`), or a precomputed `CAKeyframeAnimation`. You also have to bridge into UIKit with a `UIViewRepresentable` hosting the dot. Two more limits: anything that reads the animated value back on main still waits for main, and changing the target mid-flight still needs main.
- **No, if the stutter only comes from occasional main-thread hitches.** Then the real fix is to move the blocking work off the main thread. Switching the dot would only hide one symptom, and the rest of the UI would still freeze.

Bottom line: switch if the dot is specifically meant to stay smooth during main-thread work. Otherwise, fix the blocking.
