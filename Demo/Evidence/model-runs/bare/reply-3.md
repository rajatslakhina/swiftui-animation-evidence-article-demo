The move is reasonable, but only if the real problem is the dot freezing or hitching while the main thread is busy. The reason it helps is a bit different from what your teammate said.

**Direct answer:** SwiftUI calls `animate(value:time:context:)` on the main thread. It does this once per frame, inside its own render update, which a display link drives. If the main thread is blocked, SwiftUI stops calling it. The dot freezes, and when the thread frees up it jumps ahead to wherever the animation should be by then. A custom animation is computed frame by frame in your app's process, so it can't be handed off to the render server.

**Should we switch?**
- **If the dot hitches during main-thread work:** yes, a UIView animation fixes that. `UIView.animate` and `UIViewPropertyAnimator` create a Core Animation animation. It's set up once on the main thread, then the render server, a separate system process, plays it. So it keeps running smoothly while your main thread is stuck.
- **Your teammate's wording is slightly off.** UIKit also starts animations from the main thread. The real difference is who computes each frame afterwards: SwiftUI's custom animation needs the main thread every frame, while Core Animation doesn't need it at all once the animation is running.

**Costs of switching:**
- You have to host the dot in a `UIViewRepresentable` and keep its state in sync with SwiftUI.
- Your custom timing curve has to fit what Core Animation can express: a cubic Bézier, a spring, or a `CAKeyframeAnimation`.
- Interrupting or retargeting the animation now has to be handled in UIKit.

**Better first step:** find out what's blocking the main thread and move that work off it. That fixes every animation on the screen, not just the dot. If the dot must stay smooth no matter what, for example as a loading indicator, the Core Animation route is a sound choice.

I answered from my own knowledge, as asked, without checking any sources. One part I'm less sure of: iOS 18 let SwiftUI call some protocol methods off the main thread, such as `Shape.path(in:)` and `visualEffect`. I don't believe `CustomAnimation` is part of that, and in practice it still stops when the main thread is blocked.
