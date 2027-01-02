import SwiftUI

// The launch intro's drawing (Step 4, UX audit — approved Desktop handoff, Appendix B ported to
// SwiftUI Canvas; math only, nothing embedded). Shape/timing data: Lamis/LaunchIntroShapes.swift,
// Lamis/LaunchIntro.swift. One Canvas in a TimelineView, everything prepared once up front.

// MARK: - Easing (handoff Appendix B)

enum LaunchIntroEasing {
    static func clamp(_ x: Double, _ a: Double = 0, _ b: Double = 1) -> Double { min(b, max(a, x)) }
    static func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
    static func progress(_ t: Double, _ a: Double, _ b: Double) -> Double { clamp((t - a) / (b - a)) }
    static func sine(_ t: Double) -> Double { 0.5 - 0.5 * cos(.pi * t) }
    static func out(_ t: Double) -> Double { 1 - pow(1 - t, 3) }
    static func outQuint(_ t: Double) -> Double { 1 - pow(1 - t, 5) }
    static func back(_ t: Double) -> Double {
        let c = 1.25
        return 1 + (c + 1) * pow(t - 1, 3) + c * pow(t - 1, 2)
    }

    // A cubic Bézier easing curve (control points only, like CSS/the handoff's bracket notation),
    // solved by bisection on x — the same technique the prototype's own `bz` helper uses.
    static func cubicBezier(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) -> (Double) -> Double {
        { x in
            if x <= 0 { return 0 }
            if x >= 1 { return 1 }
            var a = 0.0, b = 1.0, t = x
            for _ in 0..<22 {
                t = (a + b) / 2
                let u = 1 - t
                let v = 3 * u * u * t * x1 + 3 * u * t * t * x2 + t * t * t
                if v < x { a = t } else { b = t }
            }
            let u = 1 - t
            return 3 * u * u * t * y1 + 3 * u * t * t * y2 + t * t * t
        }
    }

    static let pull = cubicBezier(0.55, 0, 0.08, 1)
    static let pour = cubicBezier(0.45, 0.05, 0.35, 1)
    static let settle = cubicBezier(0.2, 0.9, 0.15, 1)
    static let home = cubicBezier(0.5, 0, 0.12, 1)
    static let fly = cubicBezier(0.5, 0, 0.14, 1)

    // A point on a cubic Bézier (Najima's flight path).
    static func cubicPoint(_ p0: CGPoint, _ p1: CGPoint, _ p2: CGPoint, _ p3: CGPoint, _ t: Double) -> CGPoint {
        let s = 1 - t
        let x = s*s*s*p0.x + 3*s*s*t*p1.x + 3*s*t*t*p2.x + t*t*t*p3.x
        let y = s*s*s*p0.y + 3*s*s*t*p1.y + 3*s*t*t*p2.y + t*t*t*p3.y
        return CGPoint(x: x, y: y)
    }

    static func quadPoint(_ p0: CGPoint, _ p1: CGPoint, _ p2: CGPoint, _ t: Double) -> CGPoint {
        let u = 1 - t
        return CGPoint(x: u*u*p0.x + 2*u*t*p1.x + t*t*p2.x, y: u*u*p0.y + 2*u*t*p1.y + t*t*p2.y)
    }
}

// MARK: - Timeline constants (handoff section 5, "B3" in Appendix B)

enum LaunchIntroTiming {
    static let pour = (0.0, 0.34)
    static let pull = (0.44, 1.12)
    static let out = (0.46, 1.14)
    static let dot = (1.06, 1.28)

    // Base values (no hold). 2026-12-30 approved pass, item 2: the welcome screen and a no-habits
    // ending each hold the word a further 1s before it dissolves — mode-dependent now, never a flat
    // global shift (that earlier, reverted attempt also delayed .full and a with-habits returning
    // launch, which the approved pass explicitly excludes) — see LaunchIntroView's own `wordHold`
    // and the melt/land/cardT/etc. instance properties that apply it.
    static let _melt = 1.40
    // 2027-01-02: widened slightly (was 0.34) so the 64 cells start their dissolve more gradually
    // spread out — the stagger itself, not the per-dot flight below, is what made the word feel
    // like it broke apart all at once rather than scattering. Checked against `landT` (_melt +
    // 0.62): even the latest cell (highest `go`) still finishes its local melt well before the
    // card starts landing, so the approved landing choreography is untouched.
    static let wave = 0.36
    static let _land = 2.02
    static let lands = 0.38
    static let _card = (1.72, 2.2)
    static let _homeStart = 2.06
    // 2027-01-02: end widened slightly (was 2.82) — her flight from birth to the capsule felt a
    // little fast. Checked against `_cap` (2.74, 3.06) and `_end` (3.06): she still finishes well
    // before the capsule reveal ends and before the whole intro's own final fade, she just spends
    // a bit longer actually flying; the capsule-reveal/flight-tail overlap this was already
    // designed to have just runs a touch longer too.
    static let _naj = (2.2, 2.90)
    static let _cap = (2.74, 3.06)
    static let _end = 3.06
    static let short = 1.30

    static let homeDelays: [(String, Double)] = [
        ("greet", 0), ("date", 0.03), ("gear", 0.06), ("streak", 0.06), ("week", 0.1),
        ("title", 0.14), ("row0", 0.16), ("row1", 0.19), ("row2", 0.22), ("tab", 0.1)
    ]
}

// MARK: - One dot's resolved flight target

private struct DotTarget {
    enum Kind { case star(index: Int, u: Double), path(edgeIndex: Int, u: Double, at: Double), sky(radius: CGFloat, opacity: Double, duplicate: Bool) }
    var x: CGFloat
    var y: CGFloat
    var kind: Kind
}

// MARK: - Hungarian assignment (handoff Appendix B's `match`) — smallest total squared distance,
// computed once before the dissolve starts, never per frame.

enum LaunchIntroMatch {
    static func assign(from sources: [CGPoint], to targets: [CGPoint]) -> [Int] {
        let n = sources.count
        guard n == targets.count, n > 0 else { return Array(0..<max(n, 0)) }
        var u = [Double](repeating: 0, count: n + 1)
        var v = [Double](repeating: 0, count: n + 1)
        var p = [Int](repeating: 0, count: n + 1)
        var way = [Int](repeating: 0, count: n + 1)

        func cost(_ i: Int, _ j: Int) -> Double {
            let dx = sources[i].x - targets[j].x
            let dy = sources[i].y - targets[j].y - 100
            return dx * dx + dy * dy
        }

        for i in 1...n {
            p[0] = i
            var j0 = 0
            var minv = [Double](repeating: .greatestFiniteMagnitude, count: n + 1)
            var used = [Bool](repeating: false, count: n + 1)
            repeat {
                used[j0] = true
                let i0 = p[j0]
                var delta = Double.greatestFiniteMagnitude
                var j1 = 0
                for j in 1...n where !used[j] {
                    let cur = cost(i0 - 1, j - 1) - u[i0] - v[j]
                    if cur < minv[j] { minv[j] = cur; way[j] = j0 }
                    if minv[j] < delta { delta = minv[j]; j1 = j }
                }
                for j in 0...n {
                    if used[j] { u[p[j]] += delta; v[j] -= delta } else { minv[j] -= delta }
                }
                j0 = j1
            } while p[j0] != 0
            repeat {
                let j1 = way[j0]
                p[j0] = p[j1]
                j0 = j1
            } while j0 != 0
        }
        var result = [Int](repeating: 0, count: n)
        for j in 1...n { result[p[j] - 1] = j - 1 }
        return result
    }
}

// MARK: - The plan: where each of the 64 dots goes

private struct LaunchIntroPlan {
    var targets: [DotTarget]        // one per LaunchIntroShapes.cells entry, in order
    var edges: [(Int, Int)]
    var starPositions: [CGPoint]
    var pointScales: [CGFloat]
    var constellationIndex: Int
    var fraction: Double            // points / 100, clamped
}

private enum LaunchIntroPlanner {
    static func sky36(card: CGRect, seed: Int) -> [(CGPoint, CGFloat, Double)] {
        (0..<36).map { i -> (CGPoint, CGFloat, Double) in
            let x = CGFloat((i * 73 + seed * 19 + 11) % 347) / 347 * card.width
            let y = CGFloat((i * 47 + seed * 31 + 7) % 229) / 229 * card.height
            let r: CGFloat = i % 4 == 0 ? 0.9 : 0.55
            let o: Double = i % 3 == 0 ? 0.75 : 0.35
            return (CGPoint(x: card.minX + x + r, y: card.minY + y + r), r, o)
        }
    }

    static func build(constellationIndex: Int, points: Int, card: CGRect, drawArea: CGRect) -> LaunchIntroPlan {
        let fraction = LaunchIntroEasing.clamp(Double(points) / 100)
        let drawing = ConstellationDrawing(index: constellationIndex, progress: fraction, locked: false)
        let rawPoints = drawing.points // 0...1 normalized
        let positions = rawPoints.map { CGPoint(x: drawArea.minX + $0.x * drawArea.width, y: drawArea.minY + $0.y * drawArea.height) }
        let edges = drawing.edges
        let n = max(edges.count, 1)

        var targets: [DotTarget] = []
        for i in positions.indices where drawing.isStarLitAlongPath(i) {
            targets.append(DotTarget(x: positions[i].x, y: positions[i].y, kind: .star(index: i, u: fraction)))
        }

        // Points along each lit line, roughly evenly spaced by its drawn length.
        var roomLeft = max(0, 64 - targets.count - 26)
        if !edges.isEmpty, roomLeft > 0 {
            for (i, edge) in edges.enumerated() {
                let f = LaunchIntroEasing.clamp(fraction * Double(n) - Double(i))
                guard f > 0 else { continue }
                let a = positions[edge.0], b = positions[edge.1]
                let full = drawing.curvedLine(from: a, to: b, edgeIndex: i)
                let length = full.trimmedPath(from: 0, to: f).approximateLength()
                let count = max(1, Int((length / 7).rounded()))
                for j in 1...count where targets.count < 64 - 8 {
                    let v = Double(j) / Double(count + (f < 1 ? 0 : 1)) * f
                    let trimmed = full.trimmedPath(from: 0, to: max(0.0001, v))
                    if let p = trimmed.currentPoint {
                        targets.append(DotTarget(x: p.x, y: p.y, kind: .path(edgeIndex: i, u: min(1, (Double(i) + v) / Double(n) / max(fraction, 0.001)), at: Double(i) + v)))
                    }
                }
            }
        }
        roomLeft = 64 - targets.count

        let sky = sky36(card: card, seed: constellationIndex)
        var used = Set<Int>()
        var j = 0
        while targets.count < 64 {
            let i = (j * 5) % 36
            used.insert(i)
            let duplicate = j >= 36
            targets.append(DotTarget(x: sky[i].0.x, y: sky[i].0.y, kind: .sky(radius: sky[i].1, opacity: sky[i].2, duplicate: duplicate)))
            j += 1
        }

        let sources = LaunchIntroShapes.cells.map(\.point)
        let order = LaunchIntroMatch.assign(from: sources, to: targets.map { CGPoint(x: $0.x, y: $0.y) })
        let ordered = order.map { targets[$0] }

        return LaunchIntroPlan(
            targets: ordered, edges: edges, starPositions: positions,
            pointScales: drawing.pointScales, constellationIndex: constellationIndex, fraction: fraction
        )
    }
}

private extension Path {
    // A coarse polyline length, good enough to size how many dots a lit segment gets (handoff:
    // "the formula uses the top-left corner" level of precision is fine here too — this is a
    // dot-count heuristic, not something the reference frames check pixel-by-pixel).
    func approximateLength(steps: Int = 24) -> CGFloat {
        var length: CGFloat = 0
        var last: CGPoint?
        let step = 1.0 / CGFloat(steps)
        var t: CGFloat = 0
        while t <= 1.0001 {
            if let p = point(at: min(t, 1)) {
                if let last { length += hypot(p.x - last.x, p.y - last.y) }
                last = p
            }
            t += step
        }
        return length
    }

    // Approximates "the point at fractional length t" by trimming then reading the end point —
    // acceptable for placing a handful of dissolve dots along a short curved segment.
    func point(at t: CGFloat) -> CGPoint? {
        trimmedPath(from: 0, to: max(0.0001, t)).currentPoint
    }
}

private extension Path {
    var currentPoint: CGPoint? {
        var last: CGPoint?
        forEach { element in
            switch element {
            case .move(let p), .line(let p): last = p
            case .quadCurve(let p, _): last = p
            case .curve(let p, _, _): last = p
            case .closeSubpath: break
            }
        }
        return last
    }
}

// MARK: - Visual clock (stall-resilient)

// The raw elapsed-time clock (LaunchIntroClock/effectiveT) can jump an arbitrary amount between
// two TimelineView ticks whenever the main thread is busy elsewhere during cold launch (confirmed
// 2027-01-02, frame-by-frame against a physical-device recording: something else competing for
// the main thread — e.g. Firebase/CloudKit setup — made the entire ~1.5s word-dissolve span
// collapse into a single rendered frame: solid "وهج" on one tick, fully-scattered dots on the
// very next, with nothing in between ever drawn, and the intro finishing and handing off to Home
// essentially in the same instant). This clock decouples what's actually drawn (and when handoffs
// fire) from that raw value: it advances toward the raw elapsed time by at most `maxStepPerTick`
// seconds of animation per tick, regardless of how much real wall-clock time that tick represents,
// so a multi-second stall's backlog plays back as a brief, still-visible catch-up over the next
// several ticks instead of an instant jump. For ordinary unstalled playback (~60 ticks/s, ~0.017s
// between them) the cap never actually binds — this is identical to the raw clock whenever
// nothing stalled, which is why none of the existing timing constants above needed to change.
// A plain, non-Observable class (same reasoning as `PlanCache` below): mutated directly from
// inside the Canvas render closure, which runs outside SwiftUI's normal view-update cycle.
final class LaunchIntroVisualClock {
    private(set) var t: Double = 0
    private var hasAdvanced = false
    static let maxStepPerTick = 1.0 / 20

    @discardableResult
    func advance(towards target: Double) -> Double {
        // The very first call ever jumps straight to the target instead of capping. In the real
        // app this is always ≈0 anyway — LaunchIntroClock itself starts from the first successful
        // tick's own timestamp (see `clock.start(now: context.date)` at the call site below), so
        // there's nothing to catch up from yet on that first tick. The only time this call ever
        // sees an already-large target on its first invocation is the #Preview checkpoints below,
        // which deliberately pre-date the clock to inspect one exact instant — capping that too
        // would make every checkpoint preview show the very start of the animation instead of its
        // labeled moment, with no corresponding benefit for the real stall this type exists to fix.
        guard hasAdvanced else {
            hasAdvanced = true
            t = target
            return t
        }
        t = min(target, t + Self.maxStepPerTick)
        return t
    }
}

// MARK: - The view

struct LaunchIntroView: View {
    let mode: LaunchIntroMode
    let clock: LaunchIntroClock
    let star: LaunchIntroStarData?
    let card: CGRect
    let drawArea: CGRect
    let capsuleCenter: CGPoint
    // Item 3 (approved pass, second iteration): where the no-habits ending fades — Home's own
    // real empty-state najima position (read live, same as card/drawArea/capsuleCenter above),
    // so the intro's fade and Home's own fade-in happen at the same spot instead of two
    // different ones (which read as a "replacement" rather than one continuous character). No
    // flight, no travel — she still only ever fades in place; this only changes where "in place" is.
    let emptyStateNajimaTarget: CGPoint
    let isLight: Bool
    let onFinished: () -> Void
    let onSkip: () -> Void

    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @State private var skipStart: Double?
    // LaunchIntroPlanner.build's own doc comment says its Hungarian assignment runs "once before
    // the dissolve starts, never per frame" — but `draw(in:size:t:)` is the Canvas renderer
    // closure, called on every TimelineView tick (~60/s), so it was silently rebuilding the full
    // 64-dot plan (an O(n³) match plus per-edge path-length sampling) from scratch every frame.
    // On a cold launch, that CPU cost competes with the rest of app-launch's own main-thread work
    // for exactly the melt → card → Najima span, which is what produced the "snaps instead of
    // flows" effect confirmed frame-by-frame against the 2026-12-29 recording: the TimelineView
    // simply couldn't get a tick in often enough to show the in-between motion. A plain class
    // (not @Observable) so storing into it from inside the render closure never itself triggers a
    // SwiftUI update — only `star` changing (never happens mid-playback today) invalidates it.
    private final class PlanCache {
        var star: LaunchIntroStarData?
        var plan: LaunchIntroPlan?
    }
    @State private var planCache = PlanCache()
    // See LaunchIntroVisualClock's own comment above.
    @State private var visualClock = LaunchIntroVisualClock()
    // A3 (final work order), .short with habits only: how much later than the nominal `_melt`
    // the dissolve actually starts, resolved once — either the instant Home's own first draw
    // signals ready, or 1.2s after nominal `_melt`, whichever comes first. 0 (no change at all)
    // when Home is already ready in time, matching "light accounts should notice no difference".
    @State private var meltWait: Double = 0
    @State private var meltWaitResolved = false

    private var reduceMotion: Bool { mode == .reduceMotion }

    // Item 2 (2026-12-30 approved pass): the welcome screen and a no-habits ending each hold the
    // word a further 1s before it dissolves — never `.full` (first entry after onboarding, by its
    // own definition) and never a returning launch that already has habits. Named with a `T` suffix
    // so these can't collide with the stored `card`/reference-rect property above.
    private var wordHold: Double {
        switch mode {
        case .welcome: return 1.0
        case .short: return star?.hasHabits == false ? 1.0 : 0.0
        case .full, .none, .reduceMotion: return 0.0
        }
    }
    // A3 (final work order): `meltWait` is 0 until (and unless) the .short-with-habits gate below
    // resolves it to something else — every other mode/case is completely unaffected, same
    // principle as `wordHold` (a later phase shifts together with whatever delayed it, nothing
    // before it moves).
    private var meltT: Double { LaunchIntroTiming._melt + wordHold + meltWait }
    private var landT: Double { LaunchIntroTiming._land + wordHold + meltWait }
    private var cardT: (Double, Double) { (LaunchIntroTiming._card.0 + wordHold + meltWait, LaunchIntroTiming._card.1 + wordHold + meltWait) }
    private var homeStartT: Double { LaunchIntroTiming._homeStart + wordHold + meltWait }
    private var najT: (Double, Double) { (LaunchIntroTiming._naj.0 + wordHold + meltWait, LaunchIntroTiming._naj.1 + wordHold + meltWait) }
    private var capT: (Double, Double) { (LaunchIntroTiming._cap.0 + wordHold + meltWait, LaunchIntroTiming._cap.1 + wordHold + meltWait) }
    private var endT: Double { LaunchIntroTiming._end + wordHold + meltWait }
    // A1 (2026-12-30, second pass): the welcome screen's own ending isn't `endT` above (that
    // timing is tuned for full/short's card-and-capsule ending) — she geometrically reaches the
    // orbit's position at `welcomeArrivedT` (unchanged from before), then holds completely still
    // for a further 1.0s (per Lamis's instruction) before the swap to the real StarOrbit.
    private var welcomeArrivedT: Double { LaunchIntroTiming.short + wordHold + 1.50 }
    private var welcomeHandoffT: Double { welcomeArrivedT + 1.0 }

    var body: some View {
        // Round 3 (final correction): `.animation(minimumInterval:)`'s own documented behavior —
        // "When in `.lowFrequency` mode, return no entries, effectively pausing the animation" —
        // is exactly what Low Power Mode was doing to the word's particle dissolve. A single,
        // large motion (Najayma's flight) still reads smoothly with the few ticks that survive;
        // the 64-cell staggered dissolve needs many ticks to look like cells popping away one by
        // one rather than jumping from intact to mostly-gone in one or two frames. `.periodic`
        // has no such documented lowFrequency pause, so this Canvas keeps its real 60fps
        // regardless of power mode — same math, same design, only the scheduling API changed.
        // Scoped to just this Canvas (not StarOrbit/AnimatedStar/ShootingStar elsewhere, which
        // aren't reported as affected) and this view is removed from the hierarchy the instant
        // the intro finishes (LaunchIntroHost's own `if !isFinished` — unchanged), so this never
        // keeps ticking once Home is showing.
        TimelineView(.periodic(from: clock.startDate ?? .now, by: 1.0 / 60)) { context in
            // Starts on this exact call's date, the first time this ever renders — not whenever
            // the intro was decided. `start(now:)` is a no-op after the first call (its own
            // guard), so every later tick just reads the clock it already set. This is what
            // keeps a slow cold launch (main-thread work still running when this view first gets
            // a chance to paint) from silently eating into the animation's own budget: T=0 is
            // defined by the first pixel this Canvas actually draws, not by an earlier guess.
            let _ = clock.start(now: context.date)
            let rawT = effectiveT(at: context.date)
            // Smoothed except while explicitly skipping: skip already has its own deliberate fast
            // catch-up ("races to the end within ~0.2s" in effectiveT below), which doesn't need
            // (and shouldn't be slowed further by) this stall-recovery cap on top of it.
            let t = skipStart == nil ? visualClock.advance(towards: rawT) : rawT
            Canvas(renderer: { gfx, size in
                draw(in: &gfx, size: size, t: t)
            }, symbols: {
                // Tagged so drawNajimaSprite(_:) can resolve them with gfx.resolveSymbol(id:) —
                // without this, those ids never resolve and Najima never draws.
                Image("starCharacter").tag("starCharacter")
                Image("starSleeping").tag("starSleeping")
                Image("starWink").tag("starWink")
            })
            .onChange(of: t) { _, newValue in
                // A3 (final work order, second pass): `meltWait` used to be resolved as a single
                // jump the instant the gate was satisfied — but `meltT` stays pinned at its
                // nominal value for the whole wait before that, so the word (and everything timed
                // off it) was actually dissolving normally on the old schedule DURING the wait,
                // then snapped back to whole and re-melted from scratch the instant `meltWait`
                // jumped forward. Fixed by having `meltWait` continuously chase `t - nominalMelt`
                // on every frame while waiting — this keeps `meltT` exactly equal to "now" (so
                // the word's own melt window never actually opens: every cell's progress reads
                // 0, same as the fully-settled `drawWord` state), and simply stops moving the
                // instant the gate is satisfied, which is already exactly where `t` is — so
                // nothing jumps or replays when the wait ends.
                if !meltWaitResolved, mode == .short, star?.hasHabits == true {
                    let nominalMelt = LaunchIntroTiming._melt
                    if newValue >= nominalMelt {
                        if LaunchIntroCoordinator.shared.homeFirstDrawReady || newValue >= nominalMelt + 1.2 {
                            meltWaitResolved = true   // freeze meltWait at whatever it last chased to
                        } else {
                            meltWait = newValue - nominalMelt   // keep chasing "now" while waiting
                        }
                    }
                }
                // 2026-12-30 evaluation, second pass: the old +0.3s grace after `end` was why the
                // measured total ran to ~2.0s instead of the approved 1.76s — the fade mechanics
                // in `draw(in:)` already finish exactly at `end` now, so there's nothing left to
                // wait for. Welcome is the one exception (A1, second pass): its own ending is
                // `welcomeHandoffT`, not `endT` — the 1.0s still-hold has to finish first.
                let finishT = mode == .welcome ? welcomeHandoffT + 0.1 : endT
                if newValue >= finishT { onFinished() }
                switch mode {
                case .welcome:
                    // A1 (2026-12-30, second pass): matches drawNajimaOrbitGrowth's own
                    // `welcomeHandoffT` — she's held completely still from `welcomeArrivedT` to
                    // here, so the swap happens while nothing is moving.
                    if newValue >= welcomeHandoffT { LaunchIntroCoordinator.shared.setWelcomeNajimaLanded() }
                case .full, .short:
                    if let star, star.hasHabits {
                        if newValue >= capT.0 { LaunchIntroCoordinator.shared.setCapsuleRevealReady() }
                        if newValue >= najT.1 { LaunchIntroCoordinator.shared.setNajimaHandoffReady() }
                    } else if newValue >= meltT + 0.71 {   // matches drawNajimaSoftFade's own growth end
                        // Round 4 (approved correction): she's drawn as the wink star throughout
                        // and stays fully visible (no fade-out of her own) right up to this exact
                        // instant, so this is a single-frame swap to Home's own wink star — same
                        // sprite, same position, same size — not a cross-fade between two
                        // different-looking things. Home's own pre-existing 0.12s opacity fade-in
                        // (FirstHabitPrompt's najima) still applies on its side, but since both
                        // sides now look identical at the swap instant, that reads as a soft
                        // settle rather than a second character replacing the first.
                        LaunchIntroCoordinator.shared.setNajimaHandoffReady()
                    }
                case .none, .reduceMotion:
                    break
                }
            }
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture {
            guard skipStart == nil else { return }
            skipStart = clock.elapsed()
        }
        .accessibilityHidden(true)
    }

    private func effectiveT(at date: Date) -> Double {
        let raw = clock.elapsed(now: date)
        if let skipStart {
            let since = max(0, clock.elapsed(now: date) - skipStart)
            return min(endT, skipStart) + since * 6 // races to the end within ~0.2s
        }
        switch mode {
        case .short, .welcome: return LaunchIntroTiming.short + raw
        default: return raw
        }
    }

    // MARK: Drawing

    // 2026-12-30, "three experiences" clarification + its independent review: welcome (nobody
    // signed in) and returning/first-entry (an account, with or without habits yet) are genuinely
    // different destinations and must never share a scene. Two sub-draws, composited differently
    // per mode: `background` (the sky-colored fill) and `foreground` (word, dots, Najayma, card —
    // whatever this mode draws on top of it). For `.full`/`.short`, the background alone fades
    // early (`homeStart`) to reveal the real Home already rendering underneath (WahjApp.swift's
    // ZStack keeps ContentView live the whole time) — while the foreground keeps animating on top
    // of it, landing in the same place Home's own card already is — then the foreground itself
    // fades in the last moment, so nothing is left to jump when this view is removed. `.welcome`
    // has no equivalent "early" moment (there's no welcome-screen furniture to land in front of
    // early), so background and foreground fade out together, right at the end.
    private func draw(in gfx: inout GraphicsContext, size: CGSize, t: Double) {
        let scaleX = size.width / LaunchIntroShapes.canvasSize.width
        let scaleY = size.height / LaunchIntroShapes.canvasSize.height
        gfx.scaleBy(x: scaleX, y: scaleY)

        if mode == .reduceMotion {
            drawReduceMotion(&gfx, t: t)
            return
        }

        func background(_ gfx: inout GraphicsContext) {
            let bg = isLight && LaunchIntroEasing.sine(LaunchIntroEasing.progress(t, landT, landT + 0.44)) > 0.5
                ? AppTheme.background : Color(red: 0x33/255.0, green: 0x20/255.0, blue: 0x3F/255.0)
            gfx.fill(Path(CGRect(origin: .zero, size: LaunchIntroShapes.canvasSize)), with: .color(bg))
        }

        func foreground(_ gfx: inout GraphicsContext) {
            // Soft lavender glow behind the word, gone 0.6s after melt starts.
            let glowOpacity = 0.11 * LaunchIntroEasing.sine(LaunchIntroEasing.progress(t, 0.1, 1.2)) * (1 - LaunchIntroEasing.progress(t, meltT, meltT + 0.6))
            if glowOpacity > 0.003 {
                drawGlow(&gfx, at: LaunchIntroShapes.word.center, radius: 260, color: Color(red: 0.84, green: 0.80, blue: 0.96), opacity: glowOpacity)
            }

            if t < meltT {
                drawWord(&gfx, t: t)
            } else {
                drawMeltingWord(&gfx, t: t)
            }

            switch mode {
            case .welcome:
                // Nobody signed in: never the Home card, never a default zero-point
                // constellation — the dots spread over the whole screen, and Najayma rises to
                // the orbit instead of shrinking to a capsule that doesn't exist here.
                drawWholeScreenSky(&gfx, t: t)
                drawDotBirth(&gfx, t: t)
                drawNajimaOrbitGrowth(&gfx, t: t)
            case .full, .short:
                // 2026-12-30 evaluation (second pass): `points > 0` was still the wrong rule —
                // Home shows its card and capsule the moment a habit exists at all, regardless of
                // points (Lujain/lujainbgview.swift's `hasRealHabits`); an account with a habit
                // and 0 points was incorrectly getting the no-habits ending. `hasHabits` is
                // written from that exact same rule (HabitStore.writeLaunchIntroSnapshot).
                if let star, star.hasHabits {
                    let plan: LaunchIntroPlan
                    if let cached = planCache.plan, planCache.star == star {
                        plan = cached
                    } else {
                        plan = LaunchIntroPlanner.build(constellationIndex: star.constellationIndex, points: star.points, card: card, drawArea: drawArea)
                        planCache.star = star
                        planCache.plan = plan
                    }
                    drawCard(&gfx, t: t, plan: plan)
                    drawDissolveAndFlight(&gfx, t: t, plan: plan)
                    drawDotBirth(&gfx, t: t)
                    drawHomeEntranceHint(&gfx, t: t)
                    drawNajima(&gfx, t: t, destination: capsuleCenter)
                } else {
                    // A6 (2026-12-30, final work order): no habits yet — quiet sky, soft fade,
                    // no card, no flight. The flight this drew in the previous pass is cancelled
                    // ("not in the approved documents"); restored to the simple in-place fade.
                    drawWholeScreenSky(&gfx, t: t)
                    drawDotBirth(&gfx, t: t)
                    drawNajimaSoftFade(&gfx, t: t)
                }
            case .none, .reduceMotion:
                break
            }
        }

        switch mode {
        case .full, .short:
            let bgFade = 1 - LaunchIntroEasing.progress(t, homeStartT, homeStartT + 0.3)
            gfx.opacity = max(0, bgFade)
            background(&gfx)
            gfx.opacity = 1
            let fgFade = 1 - LaunchIntroEasing.progress(t, endT - 0.3, endT)
            gfx.opacity = max(0, fgFade)
            gfx.drawLayer { layer in foreground(&layer) }
            gfx.opacity = 1
        case .welcome:
            // 2026-12-30 evaluation: the real welcome screen (its own real `StarOrbit`, texts,
            // buttons — all already live underneath, see WahjApp.swift's ZStack) needs to start
            // showing through at the same time the approved design has the orbit itself
            // appearing (0.82–1.30s), not held back to one fade at the very end the way
            // short/full's card is. The foreground doesn't need a matching fade-out of its own:
            // the sky dots already fade themselves out (see `drawWholeScreenSky`'s own `calm`
            // term), and the drawn Najayma now stops drawing herself the instant she reaches the
            // real orbit's position (see `drawNajimaOrbitGrowth`) instead of lingering.
            let bgFade = 1 - LaunchIntroEasing.progress(t, LaunchIntroTiming.short + wordHold + 0.82, LaunchIntroTiming.short + wordHold + 1.30)
            gfx.opacity = max(0, bgFade)
            background(&gfx)
            gfx.opacity = 1
            foreground(&gfx)
        default:
            let fade = 1 - LaunchIntroEasing.progress(t, endT - 0.5, endT)
            gfx.opacity = max(0, fade)
            gfx.drawLayer { layer in
                background(&layer)
                foreground(&layer)
            }
            gfx.opacity = 1
        }
    }

    // MARK: Welcome-only drawing (experience 1: nobody signed in)

    // Restores the whole-screen dot scatter (previously `drawQuietSky`, removed 2026-12-29 by
    // mistake when the no-star case was believed to need a card — the "three experiences"
    // clarification confirms it never does). Shared by welcome and by any no-habits-yet case,
    // since the clarification gives them the identical sky treatment.
    private func drawWholeScreenSky(_ gfx: inout GraphicsContext, t: Double) {
        guard t > meltT else { return }
        for (index, cell) in LaunchIntroShapes.cells.enumerated() {
            guard index < LaunchIntroShapes.quietSky.count else { continue }
            let q = LaunchIntroShapes.quietSky[index]
            let t0 = meltT + Double(cell.go) * LaunchIntroTiming.wave + 0.07
            guard t > t0 + 0.08 else { continue }
            let f = LaunchIntroEasing.progress(t, t0, t0 + 0.95)
            let m = LaunchIntroEasing.fly(f)
            // 1.05–1.65s after the word starts breaking up (melt + 0.95 / + 1.55): the sky dots
            // fade out on their own, before the whole scene's own final fade (see `draw(in:)`).
            let calm = 1 - LaunchIntroEasing.sine(LaunchIntroEasing.progress(t, meltT + 0.95, meltT + 1.55))
            let alpha = LaunchIntroEasing.lerp(1, Double(q.opacity), LaunchIntroEasing.progress(f, 0.4, 1)) * calm
            guard alpha > 0 else { continue }
            let x = LaunchIntroEasing.lerp(Double(cell.x), Double(q.x), m)
            let y = LaunchIntroEasing.lerp(Double(cell.y), Double(q.y), m)
            let r = LaunchIntroEasing.lerp(Double(cell.r) * 0.62, LaunchIntroEasing.lerp(2.3, Double(q.size), LaunchIntroEasing.progress(f, 0.5, 1)), LaunchIntroEasing.out(LaunchIntroEasing.progress(t, t0 + 0.08, t0 + 0.4)))
            gfx.opacity = alpha
            gfx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(.white))
            gfx.opacity = 1
        }
    }

    // Najayma rises from her birth point to the welcome screen's own orbit centre (clarification
    // section 3's measured path and size table). Two growth stages, not one: she's already 62pt
    // by local 0.54s (T = short + 0.54), well before she starts travelling toward the orbit at
    // 0.62s — drawing both off the same single lerp (2026-12-30's first pass) left her stuck near
    // her tiny birth size until the travel itself began. No ring here: the real `StarOrbit`
    // (Wahj/ContentView.swift's `welcomeScreen`, already live underneath) is the orbit now —
    // its own real Najayma stays hidden (`LaunchIntroCoordinator.isPlaying`, read in
    // ContentView.swift) until this drawn one reaches (188, 226) at 183pt and disappears, so only
    // one is ever on screen at a time.
    private func drawNajimaOrbitGrowth(_ gfx: inout GraphicsContext, t: Double) {
        let born = LaunchIntroEasing.progress(t, meltT + 0.06, meltT + 0.26)
        guard born > 0 else { return }
        guard t < welcomeHandoffT else { return }   // she's handed off to the real StarOrbit from here

        let p0 = LaunchIntroShapes.dotCenter
        let control = CGPoint(x: 96, y: 300)
        let p2 = CGPoint(x: 188, y: 226)
        // A1 (2026-12-30, second pass): travel finishes at `welcomeArrivedT`; from there to
        // `welcomeHandoffT` she holds completely still at p2 (clamping the time fed into the
        // travel/size math) so the swap to the real StarOrbit happens with nothing moving —
        // a plain instant swap still showed a visible blink/jump, since the real orbit's own
        // position depends on wall-clock time, never guaranteed to match p2 at the swap instant.
        let travelT = min(t, welcomeArrivedT)
        let travel = LaunchIntroEasing.home(LaunchIntroEasing.progress(travelT, LaunchIntroTiming.short + wordHold + 0.62, welcomeArrivedT))
        let position = LaunchIntroEasing.quadPoint(p0, control, p2, travel)

        let size: Double
        if travelT < LaunchIntroTiming.short + wordHold + 0.54 {
            size = LaunchIntroEasing.lerp(Double(LaunchIntroShapes.dotRadius) * 2 * 1.2, 62,
                                          LaunchIntroEasing.progress(travelT, meltT + 0.26, LaunchIntroTiming.short + wordHold + 0.54))
        } else {
            size = LaunchIntroEasing.lerp(62, 183, travel)
        }

        drawNajimaSprite(&gfx, at: position, size: size, sleep: 0, wink: 0, opacity: born)
    }

    // No star yet and not the welcome experience (a signed-in account, or a guest, with no
    // habits yet — experience 2's no-habits ending, A6). No card, no flight, no travel: she
    // simply appears in place and grows, at `emptyStateNajimaTarget` (Home's own real empty-state
    // najima spot), and hands off there.
    // Round 4 (approved correction): drawn as the WINK star (`wink: 1`) — the same artwork as
    // Home's own najima here — and kept fully visible (no fade-out of her own) right up to the
    // instant of handoff, growing to exactly Home's own star size (112pt) by then. Previously she
    // was drawn as the plain star and faded OUT while Home's wink star faded IN separately, which
    // read as one character being replaced by another; now the same-looking star simply stays put
    // and the handoff (`.onChange(of: t)` above) is a single-frame swap, not a cross-fade.
    private func drawNajimaSoftFade(_ gfx: inout GraphicsContext, t: Double) {
        let born = LaunchIntroEasing.progress(t, meltT + 0.06, meltT + 0.26)
        guard born > 0 else { return }
        let handoff = meltT + 0.71
        guard t < handoff else { return }   // handed off to Home's own wink star from here
        // Same growth curve/duration already approved last round (slow enough to not read as a
        // zoom); the target is now 112pt — Home's own star size — so the swap above lands on an
        // identical size, not a visible jump.
        let size = LaunchIntroEasing.lerp(Double(LaunchIntroShapes.dotRadius) * 2 * 1.2, 112,
                                          LaunchIntroEasing.progress(t, meltT + 0.26, handoff))
        drawNajimaSprite(&gfx, at: emptyStateNajimaTarget, size: size, sleep: 0, wink: 1, opacity: born)
    }

    private func drawGlow(_ gfx: inout GraphicsContext, at point: CGPoint, radius: CGFloat, color: Color, opacity: Double) {
        guard opacity > 0 else { return }
        let rect = CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)
        gfx.opacity = opacity
        gfx.fill(Path(ellipseIn: rect), with: .radialGradient(
            Gradient(colors: [color.opacity(0.9), color.opacity(0)]),
            center: point, startRadius: 0, endRadius: radius
        ))
        gfx.opacity = 1
    }

    // MARK: Word — pour on, هج slides out, ج opens, dot lands (handoff timeline rows 1–5)

    private func drawWord(_ gfx: inout GraphicsContext, t: Double) {
        let k = LaunchIntroEasing.pull(LaunchIntroEasing.progress(t, LaunchIntroTiming.pull.0, LaunchIntroTiming.pull.1))
        let z = LaunchIntroEasing.lerp(LaunchIntroShapes.word.startZoom, 1, k)
        let origin = CGPoint(
            x: LaunchIntroEasing.lerp(LaunchIntroShapes.word.center.x, LaunchIntroShapes.word.zoomAnchor.x, k),
            y: LaunchIntroEasing.lerp(LaunchIntroShapes.word.center.y, LaunchIntroShapes.word.zoomAnchor.y, k)
        )

        gfx.drawLayer { layer in
            layer.translateBy(x: origin.x, y: origin.y)
            layer.scaleBy(x: z, y: z)
            layer.translateBy(x: -LaunchIntroShapes.word.zoomAnchor.x, y: -LaunchIntroShapes.word.zoomAnchor.y)

            let gradient = wordGradient()

            // The و: drawn on along its pen stroke (handoff's per-circle reveal) — each of the
            // 100 wawPenPath points is a stamped circle sized by its own half-width, revealed in
            // step with real distance along the stroke. Once fully revealed, the exact vector
            // wawPath takes over for crisp final edges.
            let u = LaunchIntroEasing.pour(LaunchIntroEasing.progress(t, LaunchIntroTiming.pour.0, LaunchIntroTiming.pour.1))
            if u > 0 {
                if u < 1 {
                    drawWawPenReveal(&layer, progress: u, gradient: gradient)
                } else {
                    layer.fill(LaunchIntroShapes.wawPath, with: gradient)
                }
            }

            // هج slides out from behind the و, clipped by its left contour until clear.
            let e = LaunchIntroEasing.pull(LaunchIntroEasing.progress(t, LaunchIntroTiming.out.0, LaunchIntroTiming.out.1))
            if t > LaunchIntroTiming.out.0 {
                layer.opacity = LaunchIntroEasing.sine(LaunchIntroEasing.progress(t, LaunchIntroTiming.out.0 + 0.15, LaunchIntroTiming.out.0 + 0.22))
                layer.drawLayer { inner in
                    if e < 1 {
                        var clip = Path()
                        let contour = LaunchIntroShapes.wawLeftContour
                        if let first = contour.first {
                            clip.move(to: CGPoint(x: first.x, y: -600))
                            clip.addLine(to: first)
                            for p in contour.dropFirst() { clip.addLine(to: p) }
                            if let last = contour.last {
                                clip.addLine(to: CGPoint(x: last.x, y: 1500))
                            }
                            clip.addLine(to: CGPoint(x: -600, y: 1500))
                            clip.closeSubpath()
                        }
                        inner.clip(to: clip)
                    }
                    inner.translateBy(x: (1 - e) * LaunchIntroShapes.word.pairSpan * 0.82, y: 0)
                    inner.fill(LaunchIntroShapes.hehPath, with: gradient)

                    let jeemOpen = 1 - LaunchIntroEasing.settle(LaunchIntroEasing.progress(t, LaunchIntroTiming.out.0 + 0.2, LaunchIntroTiming.out.1 + 0.16))
                    inner.translateBy(x: LaunchIntroShapes.word.joinHehJeem.x, y: LaunchIntroShapes.word.joinHehJeem.y)
                    inner.rotate(by: .radians(0.22 * jeemOpen))
                    inner.translateBy(x: -LaunchIntroShapes.word.joinHehJeem.x, y: -LaunchIntroShapes.word.joinHehJeem.y)
                    inner.fill(LaunchIntroShapes.jeemPath, with: gradient)
                }
            }
        }
    }

    // Each pen-path point is stamped as a filled circle sized by its own half-width (not a
    // constant stroke width), revealed in order of real cumulative distance along the 100
    // points — not by point-index fraction — so the reveal speed doesn't drift on denser stretches
    // of the sample data. The circle nearest the current reveal point eases its radius in from 0,
    // giving a soft, still-growing pen tip rather than each point popping in at full size.
    private func drawWawPenReveal(_ gfx: inout GraphicsContext, progress: Double, gradient: GraphicsContext.Shading) {
        let pts = LaunchIntroShapes.wawPenPath
        guard pts.count > 1 else { return }

        var cumulative = [Double](repeating: 0, count: pts.count)
        for i in 1..<pts.count {
            let dx = Double(pts[i].0 - pts[i - 1].0), dy = Double(pts[i].1 - pts[i - 1].1)
            cumulative[i] = cumulative[i - 1] + (dx * dx + dy * dy).squareRoot()
        }
        let total = cumulative[pts.count - 1]
        guard total > 0 else { return }
        let target = progress * total

        for i in pts.indices {
            let span = i == 0 ? cumulative[1] : cumulative[i] - cumulative[i - 1]
            let base = i == 0 ? 0 : cumulative[i - 1]
            let reveal = span > 0 ? LaunchIntroEasing.clamp((target - base) / span) : (base <= target ? 1 : 0)
            guard reveal > 0 else { continue }
            let (x, y, halfWidth) = pts[i]
            let r = Double(halfWidth) * LaunchIntroEasing.out(reveal)
            guard r > 0.1 else { continue }
            gfx.fill(Path(ellipseIn: CGRect(x: Double(x) - r, y: Double(y) - r, width: r * 2, height: r * 2)), with: gradient)
        }
    }

    private func wordGradient() -> GraphicsContext.Shading {
        .linearGradient(
            Gradient(colors: [.white, Color(red: 0.988, green: 0.976, blue: 1), Color(red: 0.925, green: 0.886, blue: 0.980)]),
            startPoint: CGPoint(x: 0, y: 306), endPoint: CGPoint(x: 0, y: 542)
        )
    }

    // MARK: The dissolve — each cell shrinks from its cover circle down to a dot (handoff: "the
    // white letter itself breaks into dots", via clipping to the circles that haven't finished).

    private func drawMeltingWord(_ gfx: inout GraphicsContext, t: Double) {
        var holes: [(CGPoint, CGFloat)] = []
        for cell in LaunchIntroShapes.cells {
            // 2027-01-02: each hole's own close (was 0.15) widened slightly alongside `wave` above,
            // for the same "less all-at-once" reason — still comfortably inside the landT margin.
            let f = LaunchIntroEasing.progress(t, meltT + Double(cell.go) * LaunchIntroTiming.wave,
                                               meltT + Double(cell.go) * LaunchIntroTiming.wave + 0.17)
            if f < 1 {
                let r = LaunchIntroEasing.lerp(Double(cell.R) * 1.04, Double(cell.r) * 0.62, LaunchIntroEasing.sine(f))
                holes.append((cell.point, CGFloat(r)))
            }
        }
        guard !holes.isEmpty else { return }
        var clip = Path()
        for (point, r) in holes { clip.addEllipse(in: CGRect(x: point.x - r, y: point.y - r, width: r * 2, height: r * 2)) }
        gfx.drawLayer { layer in
            layer.clip(to: clip)
            layer.fill(LaunchIntroShapes.wawPath, with: wordGradient())
            layer.fill(LaunchIntroShapes.hehPath, with: wordGradient())
            layer.fill(LaunchIntroShapes.jeemPath, with: wordGradient())
        }
    }

    // MARK: Card, dissolve flight, gold line, Najima, capsule — the rest of the timeline.

    private func drawCard(_ gfx: inout GraphicsContext, t: Double, plan: LaunchIntroPlan) {
        let k = LaunchIntroEasing.home(LaunchIntroEasing.progress(t, cardT.0, cardT.1))
        let rect = CGRect(
            x: LaunchIntroEasing.lerp(34, Double(card.minX), k), y: LaunchIntroEasing.lerp(236, Double(card.minY), k),
            width: LaunchIntroEasing.lerp(334, Double(card.width), k), height: LaunchIntroEasing.lerp(232, Double(card.height), k)
        )
        let corner = LaunchIntroEasing.lerp(40, 22, k)
        let opacity = LaunchIntroEasing.sine(LaunchIntroEasing.progress(t, cardT.0, cardT.0 + 0.32))
        guard opacity > 0 else { return }
        gfx.opacity = opacity
        let shape = Path(roundedRect: rect, cornerRadius: corner)
        gfx.fill(shape, with: .color(AppTheme.elevated))
        gfx.opacity = 1

        // The gold line along the earned path, same rule as Home's own card.
        let runT = LaunchIntroEasing.progress(t, landT + 0.02, landT + LaunchIntroTiming.lands + 0.06)
        guard runT > 0, plan.fraction > 0, !plan.edges.isEmpty else { return }
        let drawing = ConstellationDrawing(index: plan.constellationIndex, progress: plan.fraction, locked: false)
        var line = Path()
        for (i, edge) in plan.edges.enumerated() {
            let f = LaunchIntroEasing.clamp(plan.fraction * Double(plan.edges.count) * runT - Double(i))
            guard f > 0 else { continue }
            let full = drawing.curvedLine(from: plan.starPositions[edge.0], to: plan.starPositions[edge.1], edgeIndex: i)
            line.addPath(full.trimmedPath(from: 0, to: f))
        }
        gfx.stroke(line, with: .color(AppTheme.gold), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
    }

    private func drawDissolveAndFlight(_ gfx: inout GraphicsContext, t: Double, plan: LaunchIntroPlan) {
        guard t > meltT else { return }
        for (index, cell) in LaunchIntroShapes.cells.enumerated() {
            guard index < plan.targets.count else { continue }
            let target = plan.targets[index]
            let t0 = meltT + Double(cell.go) * LaunchIntroTiming.wave + 0.07
            // 2027-01-02: each dot's own flight (was 0.46) widened slightly so the scatter reads
            // as unhurried — star/path dots keep landing on the same `landT + lands * u` schedule
            // either way (that floor dominates for nearly all of them), so only the plain sky dots
            // that don't land on anything actually take visibly longer to settle.
            let flight = 0.52
            let landAt: Double
            if case .star(_, let u) = target.kind { landAt = max(landT + LaunchIntroTiming.lands * u, t0 + flight) }
            else if case .path(_, let u, _) = target.kind { landAt = max(landT + LaunchIntroTiming.lands * u, t0 + flight) }
            else { landAt = t0 + flight }
            guard t > t0 + 0.08 else { continue }

            let f = LaunchIntroEasing.progress(t, t0, landAt)
            let m = LaunchIntroEasing.fly(f)
            let dx = Double(target.x) - Double(cell.x), dy = Double(target.y) - Double(cell.y)
            let dist = max(1, (dx * dx + dy * dy).squareRoot())
            let bow = sin(.pi * m) * (8 + 0.14 * dist)
            let x = LaunchIntroEasing.lerp(Double(cell.x), Double(target.x), m) - dy / dist * bow
            let y = LaunchIntroEasing.lerp(Double(cell.y), Double(target.y), m) + dx / dist * bow

            let endSize: Double
            switch target.kind {
            case .star: endSize = 2.8
            case .path: endSize = 1.3
            case .sky(let r, _, _): endSize = Double(r)
            }
            let sizeGrowth: Double = LaunchIntroEasing.progress(f, 0.55, 1)
            let sizeTarget: Double = LaunchIntroEasing.lerp(2.3, endSize, sizeGrowth)
            let sizeReveal: Double = LaunchIntroEasing.out(LaunchIntroEasing.progress(t, t0 + 0.08, t0 + 0.40))
            let startR: Double = Double(cell.r) * 0.62
            let r: Double = LaunchIntroEasing.lerp(startR, sizeTarget, sizeReveal)

            var alpha = 1.0
            var color = Color(red: 0.988, green: 0.976, blue: 1)
            switch target.kind {
            case .sky(_, let o, let dup):
                alpha = dup ? 1 - LaunchIntroEasing.progress(f, 0.6, 1) : LaunchIntroEasing.lerp(1, o, LaunchIntroEasing.progress(f, 0.5, 1))
            case .path(_, _, let at):
                let litAt = plan.fraction * Double(max(plan.edges.count, 1)) * LaunchIntroEasing.progress(t, landT + 0.02, landT + LaunchIntroTiming.lands + 0.06)
                alpha = at <= litAt + 0.001 ? 0 : 1
            case .star(let i, _):
                let goldAmount = LaunchIntroEasing.progress(f, 0.75, 1)
                color = colorMix(Color(red: 0.988, green: 0.976, blue: 1), AppTheme.gold, goldAmount)
                let lockT = LaunchIntroEasing.progress(t, landAt - 0.06, landAt + 0.26)
                let keep = 1.0
                let scaleIndex = plan.pointScales.indices.contains(i) ? Double(plan.pointScales[i]) : 1
                drawStar(&gfx, at: CGPoint(x: x, y: y), baseRadius: r, progress: f, lockT: lockT, keep: keep, scale: scaleIndex, color: color)
                continue
            }
            guard alpha > 0 else { continue }
            gfx.opacity = alpha
            gfx.fill(Path(ellipseIn: CGRect(x: x - max(0.4, r), y: y - max(0.4, r), width: max(0.8, r * 2), height: max(0.8, r * 2))), with: .color(color))
            gfx.opacity = 1
        }
    }

    private func drawStar(_ gfx: inout GraphicsContext, at point: CGPoint, baseRadius: Double, progress f: Double, lockT: Double, keep: Double, scale: Double, color: Color) {
        let appear = 1 - lockT
        if appear > 0 {
            gfx.opacity = appear * keep
            gfx.fill(Path(ellipseIn: CGRect(x: point.x - baseRadius, y: point.y - baseRadius, width: baseRadius * 2, height: baseRadius * 2)), with: .color(color))
            gfx.opacity = 1
        }
        if lockT > 0 {
            let glowR = max(17 * scale, 10.5)
            drawGlow(&gfx, at: point, radius: glowR, color: AppTheme.gold, opacity: 0.85 * lockT * keep)
            gfx.opacity = lockT * keep
            gfx.fill(Path(ellipseIn: CGRect(x: point.x - 3, y: point.y - 3, width: 6, height: 6)), with: .color(AppTheme.gold))
            gfx.opacity = 1
        }
    }

    // A plain sRGB component blend — close enough for a 64-dot intro overlay, same spirit as
    // the prototype's own `mix` helper (Appendix B).
    private func colorMix(_ a: Color, _ b: Color, _ t: Double) -> Color {
        guard t > 0 else { return a }
        guard t < 1 else { return b }
        let ra = a.resolve(in: EnvironmentValues())
        let rb = b.resolve(in: EnvironmentValues())
        let f = Float(t)
        return Color(
            red: Double(ra.red + (rb.red - ra.red) * f),
            green: Double(ra.green + (rb.green - ra.green) * f),
            blue: Double(ra.blue + (rb.blue - ra.blue) * f),
            opacity: Double(ra.opacity + (rb.opacity - ra.opacity) * f)
        )
    }

    private func drawDotBirth(_ gfx: inout GraphicsContext, t: Double) {
        let born = LaunchIntroEasing.progress(t, meltT + 0.06, meltT + 0.26)
        guard t > LaunchIntroTiming.dot.0, born < 1 else { return }
        let s = LaunchIntroEasing.back(LaunchIntroEasing.progress(t, LaunchIntroTiming.dot.0, LaunchIntroTiming.dot.1)) * LaunchIntroEasing.lerp(1, 1.4, born)
        let center = LaunchIntroShapes.dotCenter
        drawGlow(&gfx, at: center, radius: LaunchIntroShapes.dotRadius * 2.8 * s, color: Color(red: 0.84, green: 0.80, blue: 0.96), opacity: 0.4)
        gfx.opacity = 1 - born
        gfx.drawLayer { layer in
            layer.translateBy(x: center.x, y: center.y)
            layer.scaleBy(x: s, y: s)
            layer.translateBy(x: -center.x, y: -center.y)
            let color = colorMix(Color(red: 1, green: 0.992, blue: 1), AppTheme.gold, born)
            layer.fill(LaunchIntroShapes.dotPath, with: .color(color))
        }
        gfx.opacity = 1
    }

    private func drawHomeEntranceHint(_ gfx: inout GraphicsContext, t: Double) {
        // Home's own real views fade/rise in underneath (handled by the host via opacity hooks);
        // the Canvas itself has nothing further to draw for this part.
    }

    private func drawNajima(_ gfx: inout GraphicsContext, t: Double, destination: CGPoint) {
        // 2026-12-30 evaluation: she used to stay drawn (and subject to draw(in:)'s own overall
        // fgFade, which starts at end-0.3 — inside her own flight) all the way to `end`, so she
        // visibly dimmed for ~0.25s before the real capsule's star ever got there. `najimaHandoffReady`
        // (.onChange(of: t) above) already flips at exactly `naj.1` — stopping her here, at the same
        // instant, means she's gone at full brightness the moment the real star takes over, not
        // faded out first.
        guard t < najT.1 else { return }
        let born = LaunchIntroEasing.progress(t, meltT + 0.06, meltT + 0.26)
        guard born > 0 else { return }
        let f = LaunchIntroEasing.home(LaunchIntroEasing.progress(t, najT.0, najT.1))
        let grow = LaunchIntroEasing.home(LaunchIntroEasing.progress(t, meltT + 0.04, meltT + 0.44))
        let start = LaunchIntroShapes.dotCenter
        let hover = sin((t - meltT) * 3.2) * 2.2 * (1 - f)
        let p0 = CGPoint(x: start.x, y: start.y + hover)
        let p1 = CGPoint(x: -10, y: 490)
        let p2 = CGPoint(x: -10, y: 200)
        let position = LaunchIntroEasing.cubicPoint(p0, p1, p2, destination, f)
        let size = LaunchIntroEasing.lerp(LaunchIntroEasing.lerp(Double(LaunchIntroShapes.dotRadius) * 2.3, 62, grow), 30, f)
            * (1 + 0.12 * sin(.pi * LaunchIntroEasing.progress(t, najT.1 - 0.02, najT.1 + 0.2)))

        let sleep = 1 - LaunchIntroEasing.progress(t, meltT + 0.36, meltT + 0.45)
        let wink = LaunchIntroEasing.progress(t, najT.1, najT.1 + 0.08)
        drawNajimaSprite(&gfx, at: position, size: size, sleep: sleep, wink: wink, opacity: born)
    }

    private func drawNajimaSprite(_ gfx: inout GraphicsContext, at point: CGPoint, size: Double, sleep: Double, wink: Double, opacity: Double) {
        guard opacity > 0, size > 1 else { return }
        drawGlow(&gfx, at: point, radius: size * 0.7, color: Color(red: 1, green: 0.88, blue: 0.55), opacity: 0.3 * opacity)
        let name = wink >= 1 ? "starWink" : (sleep >= 1 ? "starSleeping" : "starCharacter")
        guard let resolved = gfx.resolveSymbol(id: name) else { return }
        let rect = CGRect(x: point.x - 0.492 * size, y: point.y - 0.477 * size, width: size, height: size)
        gfx.opacity = opacity
        gfx.draw(resolved, in: rect)
        gfx.opacity = 1
    }

    private func drawReduceMotion(_ gfx: inout GraphicsContext, t: Double) {
        let wordAlpha = LaunchIntroEasing.sine(LaunchIntroEasing.progress(t, 0, 0.2))
        let homeAlpha = LaunchIntroEasing.sine(LaunchIntroEasing.progress(t, 0.5, 0.8))
        if homeAlpha < 1 {
            gfx.opacity = wordAlpha * (1 - homeAlpha)
            gfx.fill(LaunchIntroShapes.wawPath, with: wordGradient())
            gfx.fill(LaunchIntroShapes.hehPath, with: wordGradient())
            gfx.fill(LaunchIntroShapes.jeemPath, with: wordGradient())
            gfx.opacity = 1
        }
    }
}

// MARK: - Fixed-time previews (verification only, not shown in the app)

// RenderPreview only ever captures a single still frame, and LaunchIntroView's real clock measures
// elapsed time from whenever `.start()` was called — so to check one exact moment on the timeline,
// the clock is simply started that many seconds in the past. Each preview name is the T value from
// the handoff's reference frames (section 11), so a side-by-side check is a direct name match.
private func checkpointClock(at t: Double) -> LaunchIntroClock {
    let clock = LaunchIntroClock()
    clock.start(now: Date.now.addingTimeInterval(-t))
    return clock
}

private let previewStar = LaunchIntroStarData(constellationIndex: 0, points: 45, hasHabits: true)
private let previewCard = CGRect(x: 20, y: 222, width: 362, height: 260)
private let previewDrawArea = CGRect(x: 60, y: 244, width: 282, height: 160)
private let previewCapsuleCenter = CGPoint(x: 126.7, y: 183)

#Preview("T = 0.02 — و very early pour") {
    LaunchIntroView(mode: .full, clock: checkpointClock(at: 0.02), star: previewStar, card: previewCard,
                     drawArea: previewDrawArea, capsuleCenter: previewCapsuleCenter,
                     emptyStateNajimaTarget: CGPoint(x: previewCard.midX, y: previewCard.minY + 95), isLight: false,
                     onFinished: {}, onSkip: {})
}

#Preview("T = 0.05 — و early pour") {
    LaunchIntroView(mode: .full, clock: checkpointClock(at: 0.05), star: previewStar, card: previewCard,
                     drawArea: previewDrawArea, capsuleCenter: previewCapsuleCenter,
                     emptyStateNajimaTarget: CGPoint(x: previewCard.midX, y: previewCard.minY + 95), isLight: false,
                     onFinished: {}, onSkip: {})
}

#Preview("T = 0.15 — و mid-pour") {
    // Not one of her named reference timestamps — added to inspect the per-circle reveal itself,
    // since the pour (T 0–0.34) finishes before any of the named checkpoints below.
    LaunchIntroView(mode: .full, clock: checkpointClock(at: 0.15), star: previewStar, card: previewCard,
                     drawArea: previewDrawArea, capsuleCenter: previewCapsuleCenter,
                     emptyStateNajimaTarget: CGPoint(x: previewCard.midX, y: previewCard.minY + 95), isLight: false,
                     onFinished: {}, onSkip: {})
}

#Preview("T = 0.40 — pouring") {
    LaunchIntroView(mode: .full, clock: checkpointClock(at: 0.40), star: previewStar, card: previewCard,
                     drawArea: previewDrawArea, capsuleCenter: previewCapsuleCenter,
                     emptyStateNajimaTarget: CGPoint(x: previewCard.midX, y: previewCard.minY + 95), isLight: false,
                     onFinished: {}, onSkip: {})
}

#Preview("T = 0.80 — pulled in") {
    LaunchIntroView(mode: .full, clock: checkpointClock(at: 0.80), star: previewStar, card: previewCard,
                     drawArea: previewDrawArea, capsuleCenter: previewCapsuleCenter,
                     emptyStateNajimaTarget: CGPoint(x: previewCard.midX, y: previewCard.minY + 95), isLight: false,
                     onFinished: {}, onSkip: {})
}

// The six checkpoints below sit at or after `melt`, so each is the old named T plus the same
// +1s wordHoldExtension (2026-12-29) — still the same named moment (melt begins, dissolving,
// etc.), just re-pointed at where that moment now actually falls on the shifted timeline.

#Preview("T = 2.40 — melt begins") {
    LaunchIntroView(mode: .full, clock: checkpointClock(at: 2.40), star: previewStar, card: previewCard,
                     drawArea: previewDrawArea, capsuleCenter: previewCapsuleCenter,
                     emptyStateNajimaTarget: CGPoint(x: previewCard.midX, y: previewCard.minY + 95), isLight: false,
                     onFinished: {}, onSkip: {})
}

#Preview("T = 2.60 — dissolving") {
    LaunchIntroView(mode: .full, clock: checkpointClock(at: 2.60), star: previewStar, card: previewCard,
                     drawArea: previewDrawArea, capsuleCenter: previewCapsuleCenter,
                     emptyStateNajimaTarget: CGPoint(x: previewCard.midX, y: previewCard.minY + 95), isLight: false,
                     onFinished: {}, onSkip: {})
}

#Preview("T = 2.80 — dot born") {
    LaunchIntroView(mode: .full, clock: checkpointClock(at: 2.80), star: previewStar, card: previewCard,
                     drawArea: previewDrawArea, capsuleCenter: previewCapsuleCenter,
                     emptyStateNajimaTarget: CGPoint(x: previewCard.midX, y: previewCard.minY + 95), isLight: false,
                     onFinished: {}, onSkip: {})
}

#Preview("T = 3.12 — card in, line drawing") {
    LaunchIntroView(mode: .full, clock: checkpointClock(at: 3.12), star: previewStar, card: previewCard,
                     drawArea: previewDrawArea, capsuleCenter: previewCapsuleCenter,
                     emptyStateNajimaTarget: CGPoint(x: previewCard.midX, y: previewCard.minY + 95), isLight: false,
                     onFinished: {}, onSkip: {})
}

#Preview("T = 3.42 — Najima flying") {
    LaunchIntroView(mode: .full, clock: checkpointClock(at: 3.42), star: previewStar, card: previewCard,
                     drawArea: previewDrawArea, capsuleCenter: previewCapsuleCenter,
                     emptyStateNajimaTarget: CGPoint(x: previewCard.midX, y: previewCard.minY + 95), isLight: false,
                     onFinished: {}, onSkip: {})
}

#Preview("T = 3.60 — Najima near capsule") {
    LaunchIntroView(mode: .full, clock: checkpointClock(at: 3.60), star: previewStar, card: previewCard,
                     drawArea: previewDrawArea, capsuleCenter: previewCapsuleCenter,
                     emptyStateNajimaTarget: CGPoint(x: previewCard.midX, y: previewCard.minY + 95), isLight: false,
                     onFinished: {}, onSkip: {})
}

#Preview("T = 4.06 — end, Home settled") {
    LaunchIntroView(mode: .full, clock: checkpointClock(at: 4.06), star: previewStar, card: previewCard,
                     drawArea: previewDrawArea, capsuleCenter: previewCapsuleCenter,
                     emptyStateNajimaTarget: CGPoint(x: previewCard.midX, y: previewCard.minY + 95), isLight: false,
                     onFinished: {}, onSkip: {})
}
