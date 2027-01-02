import SwiftUI

// A brief, wordless Najima reaction at the exact moment a habit's own ring/checkbox reaches
// "done" — reusing the existing starWink illustration and AnimatedStar's own float/glow/tilt,
// for a couple of seconds, right where the completion happened. Not a new asset, not a new
// animation system: just the already-shipped star, shown briefly instead of only ever appearing
// in a static header line or the separate constellation-completion screen (UX audit finding #1,
// 2026-12-28). HabitCard and Lujain/Habit.swift's DashboardHabitRow each drive one of these from
// their own `habit.isDoneToday`/`habit.isDone`, so the pop always sits on the row just completed.
struct HabitCompletionReaction: View {
    var isShowing: Bool
    var size: CGFloat = 40

    var body: some View {
        Group {
            if isShowing {
                AnimatedStar(imageName: "starWink", size: size)
                    // AnimatedStar layers a shadow, a radial-gradient glow, and its own
                    // scale/rotation/offset on top of the image — separate render passes. Without
                    // this, the transition below faded each of those layers independently instead
                    // of the star as one flattened unit, which is what showed as a brief glitch
                    // right as Najima appeared on a physical device (2027-01-02 fix) — the same
                    // compositing-order issue Wahj/AddHabitView.swift's save button already works
                    // around for its own shadow+text layering.
                    .compositingGroup()
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)   // the row's own accessibilityValue already says it's done
    }
}

// How long the reaction stays up once triggered, and the one place to change it.
enum HabitCompletionReactionTiming {
    static let visibleDuration: Duration = .milliseconds(1100)
}
