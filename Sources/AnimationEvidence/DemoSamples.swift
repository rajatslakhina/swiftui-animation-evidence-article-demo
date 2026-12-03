import Foundation

/// Inputs the demo app shows. Kept in the library so the tests check them too.
public enum DemoSamples {
    /// The question the demo's prompt screen asks about its own run.
    public static let question = """
    A teammate wants to move our dot's offset animation from a SwiftUI CustomAnimation \
    to a UIView animation, because "SwiftUI drives animations from the main thread". Should we?
    """

    /// Hand-written for the demo to show the check. Not output from a model.
    /// The second item says it needs the main-thread claim to be true; the iOS runs refuted it.
    public static let handWrittenReply = #"""
    [
      {"advice": "Keep CustomAnimation math pure: no reads of @MainActor view-model state inside animate.",
       "assumption": "On iOS, SwiftUI can call animate on a thread other than main.",
       "evidence": ["threads", "env"], "assumesTrue": [],
       "falsifier": "Run the probe on each OS we ship; if every call is on main, this rule buys nothing."},
      {"advice": "Move the dot's offset animation to UIView.animate so it stops depending on the main thread.",
       "assumption": "SwiftUI calls a custom animation from the main thread every frame.",
       "evidence": ["threads"], "assumesTrue": ["custom-animation-on-main"],
       "falsifier": "Count animate calls by thread."}
    ]
    """#
}
