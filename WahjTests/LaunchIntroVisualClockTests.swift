//
//  LaunchIntroVisualClockTests.swift
//  WahjTests
//
//  2027-01-02 fix: the launch intro's word-dissolve collapsed into a single rendered frame
//  (confirmed frame-by-frame against a physical-device recording) whenever something else
//  stalled the main thread during the critical melt window — the raw elapsed-time clock simply
//  jumped past the entire dissolve between two ticks. LaunchIntroVisualClock decouples what's
//  drawn from that raw value by capping how far it may advance per tick, regardless of how much
//  real time that tick represents.
//

import Testing
@testable import Wahj

struct LaunchIntroVisualClockTests {
    @Test func tracksTheTargetExactlyWhenStepsAreSmall() {
        // Ordinary 60fps playback: each tick's target only advances by ~1/60s, well under the
        // cap, so the visual clock must track it exactly — no behavior change for unstalled
        // playback, which is the whole point of the fix.
        let clock = LaunchIntroVisualClock()
        var target = 0.0
        for _ in 0..<120 {
            target += 1.0 / 60
            #expect(clock.advance(towards: target) == target)
        }
    }

    @Test func capsTheStepAfterALargeJumpInTheTarget() {
        // Normal playback up to just before melt starts (many small ticks, as a real TimelineView
        // would deliver), then a stall: the target jumps far ahead in a single tick (main-thread
        // contention). The clock must not jump with it — the whole reason the dissolve used to
        // vanish in one frame.
        let clock = LaunchIntroVisualClock()
        var target = 0.0
        while target < 1.4 {
            target += 1.0 / 60
            _ = clock.advance(towards: target)
        }
        let before = clock.t
        let afterStall = clock.advance(towards: 3.0)   // a ~1.6s stall hits right here
        #expect(afterStall < 3.0)
        // Floating-point accumulation over the many small ticks above, not a real behavior
        // difference — the step itself must still be capped to (approximately) maxStepPerTick.
        #expect(abs((afterStall - before) - LaunchIntroVisualClock.maxStepPerTick) < 0.0001)
    }

    @Test func eventuallyCatchesUpToTheTargetAfterAStall() {
        // Normal playback first (so the stall below is a real mid-playback jump, not the very
        // first call — see instantlyJumpsToTheTargetOnTheVeryFirstCall for that separate case).
        // The backlog must fully clear given enough subsequent ticks — the intro still finishes,
        // just slightly later than raw elapsed time, instead of never rendering the gap at all.
        let clock = LaunchIntroVisualClock()
        var target = 0.0
        while target < 1.4 {
            target += 1.0 / 60
            _ = clock.advance(towards: target)
        }
        target = 3.0   // the stall
        var reached = false
        for _ in 0..<(Int(target / LaunchIntroVisualClock.maxStepPerTick) + 2) {
            if clock.advance(towards: target) == target { reached = true; break }
        }
        #expect(reached)
    }

    @Test func neverExceedsTheTarget() {
        // Monotonic and bounded: the visual clock can coast back down immediately when the
        // target itself resets backward (e.g. a fresh intro replay after onboarding finishes),
        // since min(target, ...) always prefers the smaller value — no stale-residue special case needed.
        let clock = LaunchIntroVisualClock()
        var target = 0.0
        while target < 1.4 {
            target += 1.0 / 60
            _ = clock.advance(towards: target)
        }
        var caughtUp = 0.0
        while caughtUp < 3.0 { caughtUp = clock.advance(towards: 3.0) }   // fully caught up
        #expect(clock.t == 3.0)
        let afterReset = clock.advance(towards: 0.02)   // a brand-new intro starts fresh
        #expect(afterReset == 0.02)
    }

    @Test func instantlyJumpsToTheTargetOnTheVeryFirstCall() {
        // In the real app this never matters (LaunchIntroClock always starts at the first
        // successful tick, so the first call's target is always ≈0) — this is what keeps the
        // #Preview checkpoints in this same file showing their exact labeled instant instead of
        // the very start of the animation, since those deliberately pre-date the clock.
        let clock = LaunchIntroVisualClock()
        #expect(clock.advance(towards: 2.60) == 2.60)
    }
}
