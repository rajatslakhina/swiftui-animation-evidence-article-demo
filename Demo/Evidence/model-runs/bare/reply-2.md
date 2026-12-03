Mostly yes, if the goal is for the dot to keep moving smoothly when the main thread stalls. The teammate's reasoning holds for `CustomAnimation`, although "SwiftUI drives all animations on the main thread" is broader than what I can confirm.

**Direct answer:** On iOS, SwiftUI calls `animate(value:time:context:)` on the main thread, once per frame, as part of its update cycle. It does not keep calling it while the main thread is blocked, so the animation freezes. When the main thread frees up, SwiftUI evaluates the elapsed time, so the dot jumps forward instead of resuming smoothly.

**Why the switch helps:** `UIView.animate`, like any Core Animation animation, is set up on the main thread. After it is committed, the system's render server runs it in a separate process. It keeps playing at full frame rate even if your main thread hangs.

**Trade-offs to weigh first:**
- **The custom curve may not carry over.** `CustomAnimation` can run any Swift code each frame. Core Animation only supports timing functions, springs and keyframes, so the curve has to fit one of those or be approximated with a `CAKeyframeAnimation`.
- **Extra plumbing.** You'd need to bridge into UIKit, which affects how interruptions, retargeting and state sync work. The view's model value jumps straight to the end value while the on-screen layer animates.
- **It hides the real problem.** A dot that stutters means the main thread is blocked. Moving the animation off-thread fixes the dot, but every other SwiftUI update, gesture and touch response still hitches. If you can move the blocking work off the main thread, that is the better fix. Use the Core Animation route when the stall can't be avoided and the dot's motion has to stay smooth, for example a loading indicator during heavy work.
