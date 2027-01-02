import SwiftUI
import UIKit

// The launch intro (Step 4, UX audit finding — approved Desktop handoff, 28 Dec 2026): rules,
// persistence and timing live here; the actual drawing is Lamis/LaunchIntroView.swift, and the
// letter/dot shape data is Lamis/LaunchIntroShapes.swift. Kept in three files on purpose, so each
// can be checked against the handoff independently.

// MARK: - Which version plays (handoff section 2 — first match wins)

// 2026-12-30: three genuinely separate experiences (the "three experiences" clarification,
// superseding the original handoff wherever they differ) — `.short` used to cover both nobody
// signed in yet and a returning, already-onboarded person, which is why they shared one Home-
// shaped ending that made no sense for someone who'd never seen Home. Now split.
enum LaunchIntroMode: Equatable {
    case none
    case welcome       // nobody signed in, guest not chosen — 1.76 s, ends on the welcome screen
    case full          // onboarding just finished, Home opens for the first time — 3.06 s
    case short         // returning, onboarding already complete — plays from T = 1.30, total 1.76 s
    case reduceMotion  // two fades — 0.80 s
}

// MARK: - A tiny, fast local copy of "what to draw", independent of sign-in/iCloud timing

// The short version needs this ~1.10 s after launch, which can be well before the real sign-in
// check (openIdentity() in Wahj/ContentView.swift) resolves — especially the first check after
// restoring a Google session. So HabitStore saves this itself, every time it recomputes progress
// (same moment Shared/WidgetSnapshot.swift's own snapshot is written), and the intro only ever
// reads it — it never computes progress itself, and never writes personal data.
struct LaunchIntroSnapshot: Codable, Equatable {
    var owner: String
    var constellationIndex: Int
    var points: Int
    // 2026-12-30 evaluation: whether to show the card at all must follow Home's own rule
    // (`hasRealHabits` in Lujain/lujainbgview.swift: at least one non-demo habit exists), never
    // points — an account with a habit and 0 points still gets Home's card and capsule, and the
    // intro has to match. `points` alone stays for the constellation's own fill, unrelated to
    // whether the card exists in the first place.
    var hasHabits: Bool

    private static let key = "launchIntro.snapshot.v1"

    static func load() -> LaunchIntroSnapshot? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(LaunchIntroSnapshot.self, from: data)
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        UserDefaults.standard.set(data, forKey: Self.key)
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: key)
    }

    // A fast, synchronous guess at who's signed in, without iCloud/async checks — same
    // precedence and id-construction Lamis/Persistence/AppIdentity.swift's own (async)
    // signedInOwner() uses, read-only (never writes anything AppIdentity owns).
    static func quickOwnerGuess() -> String? {
        if let id = UserDefaults.standard.string(forKey: AppIdentity.appleUserKey) {
            return AppIdentity.owner(forAppleUser: id)
        }
        if let id = UserDefaults.standard.string(forKey: AppIdentity.googleUserKey) {
            return AppIdentity.owner(forGoogleUser: id)
        }
        if UserDefaults.standard.bool(forKey: AppIdentity.withoutAccountKey) { return AppIdentity.localOwner }
        return nil
    }

    // Only trust the snapshot for the account that's actually (probably) signed in right now.
    static func forCurrentAccount() -> LaunchIntroSnapshot? {
        guard let snapshot = load(), snapshot.owner == quickOwnerGuess() else { return nil }
        return snapshot
    }
}

// MARK: - Cross-cutting signal: onboarding just finished, and "the intro is still playing"

// SignedInRootView observes hasCompletedOnboarding's own false→true transition (handoff: observe
// it there instead of editing every place it's set) and reports it here; RootView/SignedInRootView
// read `isPlaying` to hold their pop-ups until the intro ends. A plain MainActor singleton, not an
// environment object, on purpose: LaunchIntroHost lives at the very top of the view tree (a sibling
// of ContentView in Wahj/WahjApp.swift) while SignedInRootView/RootView live far beneath
// ContentView's own signed-in branch — threading one more environment value across that boundary
// would mean a second edit to WahjApp.swift beyond the one approved line. @Observable tracks a
// plain shared-instance property access the same way it tracks an environment one.
@MainActor
@Observable
final class LaunchIntroCoordinator {
    static let shared = LaunchIntroCoordinator()
    private init() {}

    // Set by SignedInRootView the moment hasCompletedOnboarding flips false→true, read once by
    // LaunchIntroHost's own decision and then always cleared, so it can't fire twice.
    fileprivate(set) var fullVersionRequested = false
    // True for the whole time any version (including the reduce-motion fades) is on screen.
    private(set) var isPlaying = false

    // 2026-12-30 evaluation, second pass: `isPlaying` alone left a visible gap — the drawn
    // Najayma stops at her exact arrival moment, but the real one (hidden on `isPlaying`) only
    // reappeared once the whole intro finished, ~0.3–0.5s later. These flip once, at the precise
    // moment each real element should take over, so there's no gap and no need to wait for the
    // whole intro to end. Two separate flags because they happen at different times on the
    // returning path: Najayma's handoff happens when she arrives at the capsule; Home's own
    // "habits left" capsule starts revealing slightly earlier, as she's still arriving (the
    // approved capsule-opening animation overlaps the tail of her flight).
    //
    // Default `true` on purpose: most of the time no intro is playing at all (an ordinary tab
    // switch, an invite link, VoiceOver, background-return), and the real Najayma/capsule must
    // never be hidden then. `setPlaying(true)` only suppresses them for a mode that actually
    // draws a competing Najayma of its own; `setPlaying(false)` (every path to `finish()`,
    // including a tap-to-skip or Reduce Motion, which never fire the precise handoffs below)
    // always restores both as a safety net.
    private(set) var najimaHandoffReady = true
    private(set) var capsuleRevealReady = true
    // A1 (2026-12-30, second pass): the instant the welcome screen's drawn Najayma finishes her
    // 1s still-hold and hands off to the real `StarOrbit` (Wahj/SpaceBackground.swift) — read
    // directly by StarOrbit itself, not passed as an init parameter, so none of its many call
    // sites need to change (Phase4VisualTests pins the literal "StarOrbit {" call syntax). Nil
    // everywhere except the brief window right after exactly this handoff.
    private(set) var welcomeNajimaLandedAt: Date?
    // A3 (final work order): whether Home's own first draw has actually appeared on screen —
    // read by the with-habits returning launch (.short) to decide whether it's safe to start the
    // word's dissolve yet, instead of guessing from a fixed delay. Set once, from HomeView's own
    // first appearance (Lujain/lujainbgview.swift); never guessed from timing.
    private(set) var homeFirstDrawReady = false

    func setHomeFirstDrawReady() {
        guard !homeFirstDrawReady else { return }
        homeFirstDrawReady = true
    }

    // A5 (final work order): Home's own real card/constellation-drawing/capsule-star frames,
    // already converted to the launch intro's 402pt-wide reference canvas (each reporting site
    // does its own ÷ scale, since it already knows the real screen width when it measures) — read
    // by LaunchIntroHost so the drawn card and Najayma's landing spot match Home's actual current
    // layout (device size, Dynamic Type, Arabic/English) instead of a fixed approximation. nil
    // until Home has actually appeared at least once with a real habit (the one case these are
    // ever needed); LaunchIntroHost falls back to the fixed approximation until then. Kept live
    // (not captured once) since rotation/Dynamic Type/language can all change it later.
    private(set) var homeCardFrame: CGRect?
    private(set) var homeDrawAreaFrame: CGRect?
    private(set) var homeCapsuleStarCenter: CGPoint?

    func setHomeCardFrame(_ frame: CGRect) { homeCardFrame = frame }
    func setHomeDrawAreaFrame(_ frame: CGRect) { homeDrawAreaFrame = frame }
    func setHomeCapsuleStarCenter(_ point: CGPoint) { homeCapsuleStarCenter = point }

    // Item 3 (approved pass, second iteration): Home's real empty-state najima center
    // (FirstHabitPrompt, Lujain/lujainbgview.swift) — read by the no-habits ending so the
    // intro's own fade happens at the same spot Home's star fades in at, instead of a different,
    // fixed point (which read as a "replacement" rather than one continuous character).
    private(set) var homeEmptyStateNajimaCenter: CGPoint?
    func setHomeEmptyStateNajimaCenter(_ point: CGPoint) { homeEmptyStateNajimaCenter = point }

    func requestFullVersion() {
        fullVersionRequested = true
    }

    fileprivate func consumeFullVersionRequest() -> Bool {
        defer { fullVersionRequested = false }
        return fullVersionRequested
    }

    fileprivate func setPlaying(_ playing: Bool) {
        isPlaying = playing
        if playing {
            najimaHandoffReady = false
            capsuleRevealReady = false
            welcomeNajimaLandedAt = nil
            homeFirstDrawReady = false
        } else {
            najimaHandoffReady = true
            capsuleRevealReady = true
        }
    }

    // Called from LaunchIntroView.swift (a different file, same module) at the exact moment each
    // handoff should happen — not `fileprivate` like the setters above, which are only ever
    // touched from this file.
    // Guarded so a once-crossed time threshold (checked every frame from LaunchIntroView's own
    // `.onChange(of: t)`) only ever actually mutates the property once — an unconditional set
    // would still be a no-op value-wise, but @Observable notifies on every `set`, not just real
    // changes, which would mean every view reading this re-renders 60 times a second for the
    // rest of the intro. Home, with its own habits list, is exactly the view that can't afford that.
    func setNajimaHandoffReady() {
        guard !najimaHandoffReady else { return }
        najimaHandoffReady = true
    }

    // Welcome-only (A1): same guarded once-only shape as setNajimaHandoffReady, but also stamps
    // the moment itself, which StarOrbit reads to grow its own orbit amplitude from zero.
    // (Round 2 briefly reused this same mechanism for the no-habits ending's wink star too, via a
    // setEmptyStateNajimaLanded() wrapper — reverted in round 3: AnimatedStar no longer reads an
    // entrance signal at all, so that wrapper had no remaining caller and was removed.)
    func setWelcomeNajimaLanded() {
        guard !najimaHandoffReady else { return }
        najimaHandoffReady = true
        welcomeNajimaLandedAt = Date()
    }

    func setCapsuleRevealReady() {
        guard !capsuleRevealReady else { return }
        capsuleRevealReady = true
    }

    // A1/item 2 (approved pass, third iteration): 1 normally (full, ordinary motion). Ramps 0→1
    // right after a handoff (welcome screen's orbit, or the no-habits ending's wink star) —
    // shared by StarOrbit (its own orbit amplitude) and AnimatedStar (its ambient float/tilt/glow)
    // so NEITHER pops in at full strength the instant she's handed off; both grow in together
    // from the same still moment. Was 0.6s, which left her looking essentially motionless for up
    // to 1.6s combined with the preceding 1.0s hold — read as "frozen" rather than smooth.
    // Shortened to remove the pop without the extended stillness.
    private static let entranceRampDuration = 0.175
    static func welcomeEntranceProgress(at date: Date) -> Double {
        guard let landedAt = shared.welcomeNajimaLandedAt else { return 1 }
        let dt = date.timeIntervalSince(landedAt)
        guard dt > 0 else { return 0 }
        return LaunchIntroEasing.out(LaunchIntroEasing.progress(dt, 0, entranceRampDuration))
    }

    // Test-only: exposes the same consume-once behavior consumeFullVersionRequest() has, for
    // WahjTests (a different file, so it can't call the fileprivate method directly).
    func consumeFullVersionRequestForTesting() -> Bool {
        consumeFullVersionRequest()
    }
}

// MARK: - Deciding what to play (handoff section 2)

enum LaunchIntroDecision {
    // Whether this process has ever been backgrounded before — a cold launch starts `.active`
    // (or `.inactive` → `.active`) without ever passing through `.background` first, so this
    // distinguishes "fresh launch" from "returning from background" without guessing from timing.
    @MainActor private static var hasBeenBackgrounded = false
    // Computed once per process (handoff: "a static flag, like launchTabReset in
    // Wahj/ContentView.swift, because changing language rebuilds ContentView").
    @MainActor private static var decided: LaunchIntroMode?

    @MainActor static func noteScenePhase(_ phase: ScenePhase) {
        if phase == .background { hasBeenBackgrounded = true }
    }

    // `openedFromInvite`: InviteInbox already has a pending code (Shared/SharedJourneys.swift) —
    // true whether the link arrived before this launch (saved) or during it.
    //
    // The three-experiences clarification's own routing table (section 6), decided synchronously
    // from the three saved values already on the device — never waiting on openIdentity(), and
    // never choosing the welcome experience just because the star/points/account check hasn't
    // resolved yet. `quickOwnerGuess()` (below) is the same fast, synchronous guess
    // LaunchIntroSnapshot itself uses; `hasCompletedOnboarding` is read the same way, from that
    // likely account's own defaults (HabitStore.accountDefaults), without needing a HabitStore.
    @MainActor static func decide(
        voiceOverRunning: Bool,
        reduceMotion: Bool,
        openedFromInvite: Bool
    ) -> LaunchIntroMode {
        if let decided { return decided }

        let mode: LaunchIntroMode
        if voiceOverRunning {
            mode = .none
        } else if hasBeenBackgrounded {
            mode = .none
        } else if openedFromInvite {
            mode = .none
        } else if reduceMotion {
            mode = .reduceMotion
        } else if LaunchIntroCoordinator.shared.consumeFullVersionRequest() {
            mode = .full
        } else if let owner = LaunchIntroSnapshot.quickOwnerGuess() {
            // Onboarding not yet complete for this likely account: no intro (closest safe match
            // to the clarification's "quiet sky, then fade to onboarding, no orbit" — onboarding
            // itself opens immediately, with nothing to build a fourth distinct scene for).
            mode = HabitStore.accountDefaults(for: owner).bool(forKey: "hasCompletedOnboarding") ? .short : .none
        } else {
            mode = .welcome
        }
        decided = mode
        return mode
    }

    // Test-only: lets WahjTests reset the static decision between cases.
    @MainActor static func resetForTesting() {
        hasBeenBackgrounded = false
        decided = nil
    }
}

// MARK: - The clock

// T is seconds since the scene became active AND the first frame actually showed (handoff:
// "not at process start (iOS can prewarm the app)") — never accumulated frame-by-frame, so a
// slow frame skips ahead instead of extending the intro.
@MainActor
final class LaunchIntroClock {
    private(set) var startDate: Date?

    func start(now: Date = .now) {
        guard startDate == nil else { return }
        startDate = now
    }

    func elapsed(now: Date = .now) -> TimeInterval {
        guard let startDate else { return 0 }
        return max(0, now.timeIntervalSince(startDate))
    }
}

// MARK: - The "seen" key (handoff section 2 — first entry)

enum LaunchIntroFullSeen {
    static let key = "launchIntro.fullSeen.v1"

    // The account's own defaults (HabitStore.accountDefaults(for:)), never the device-wide ones —
    // two accounts on the same device each get their own first full intro.
    static func hasSeen(_ defaults: UserDefaults) -> Bool {
        defaults.bool(forKey: key)
    }

    static func markSeen(_ defaults: UserDefaults) {
        defaults.set(true, forKey: key)
    }
}

// MARK: - A5: converting a real, measured (global-space) frame to the intro's 402pt-wide
// reference canvas — the same ÷0.978-style conversion the fixed approximations already used,
// just computed from the real screen width instead of a fixed guess, so it stays correct on
// every device size, Dynamic Type setting, and layout direction.
enum LaunchIntroReferenceSpace {
    static func convert(_ frame: CGRect) -> CGRect {
        let scale = UIScreen.main.bounds.width / 402
        guard scale > 0 else { return frame }
        return CGRect(x: frame.minX / scale, y: frame.minY / scale, width: frame.width / scale, height: frame.height / scale)
    }

    static func convert(_ point: CGPoint) -> CGPoint {
        let scale = UIScreen.main.bounds.width / 402
        guard scale > 0 else { return point }
        return CGPoint(x: point.x / scale, y: point.y / scale)
    }
}

// MARK: - What the dots become (handoff section 3)

struct LaunchIntroStarData: Equatable {
    var constellationIndex: Int
    var points: Int
    var hasHabits: Bool
}

// MARK: - The host (lives in Lamis/LaunchIntro.swift, not LaunchIntroView.swift, so it can reach
// LaunchIntroCoordinator's fileprivate setters directly)

struct LaunchIntroHost: View {
    @Environment(InviteInbox.self) private var inviteInbox
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverStatus
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.colorScheme) private var colorScheme

    @State private var mode: LaunchIntroMode = .none
    @State private var isFinished = false
    @State private var clock = LaunchIntroClock()
    @State private var hasDecidedInitial = false

    // A5 (final work order): Home's own real layout, reported live (Lujain/HomeConstellationCard.swift,
    // Lujain/lujainbgview.swift's DashboardHeader) via LaunchIntroCoordinator — reading these
    // directly here (not through a closure) is what makes this view's body re-evaluate the
    // instant Home reports its real geometry, so the drawn card/Najayma destination are never
    // stuck at whatever was available on the very first frame. The fixed values below are only
    // the fallback for the brief moment before Home has appeared at least once this launch
    // (handoff section 4's original reference-canvas values, corrected 2026-12-30 against the
    // independent review's own on-device deltas) — kept only as that fallback, never trusted as
    // final on their own anymore.
    private var card: CGRect {
        LaunchIntroCoordinator.shared.homeCardFrame ?? CGRect(x: 20, y: 232, width: 362, height: 266)
    }
    private var drawArea: CGRect {
        LaunchIntroCoordinator.shared.homeDrawAreaFrame ?? CGRect(x: 60, y: 257, width: 282, height: 160)
    }
    private var capsuleCenter: CGPoint {
        LaunchIntroCoordinator.shared.homeCapsuleStarCenter ?? CGPoint(x: 143.1, y: 191.2)
    }
    // Item 3 (approved pass, second iteration): same pattern as card/drawArea/capsuleCenter
    // above — Home's real empty-state najima position once FirstHabitPrompt has reported it,
    // falling back to its own approximate slot near the top of `card` before that.
    private var emptyStateNajimaTarget: CGPoint {
        LaunchIntroCoordinator.shared.homeEmptyStateNajimaCenter ?? CGPoint(x: card.midX, y: card.minY + 95)
    }

    private var star: LaunchIntroStarData? {
        guard let snapshot = LaunchIntroSnapshot.forCurrentAccount() else { return nil }
        return LaunchIntroStarData(constellationIndex: snapshot.constellationIndex, points: snapshot.points,
                                   hasHabits: snapshot.hasHabits)
    }

    var body: some View {
        // A real root cause, confirmed by direct on-device tracing: `mode` starts at `.none`,
        // so on the very first composition the conditional content below is empty — and a
        // Group (or any container) whose only child is empty resolves to EmptyView. Lifecycle
        // modifiers (`.task`, `.onAppear`, even `.overlay`) attached to something that resolves
        // to EmptyView are not guaranteed to fire in SwiftUI — which meant decideInitial() could
        // never run, mode stayed `.none` forever, and the intro silently never appeared. The
        // `Color.clear` below is a permanent, never-empty anchor so this ZStack always has real
        // content to attach lifecycle modifiers to, regardless of what `mode` is.
        ZStack {
            Color.clear
            if !isFinished, mode != .none {
                LaunchIntroView(
                    mode: mode,
                    clock: clock,
                    star: star,
                    card: card,
                    drawArea: drawArea,
                    capsuleCenter: capsuleCenter,
                    emptyStateNajimaTarget: emptyStateNajimaTarget,
                    isLight: colorScheme == .light,
                    onFinished: { finish() },
                    onSkip: {}
                )
                .transition(.opacity)
            }
        }
        .allowsHitTesting(!isFinished && mode != .none)
        .onAppear { decideInitial() }
        // The full version is a separate, later event (onboarding finishing, any time during the
        // session) from the initial launch decision — never the same cached decision.
        .onChange(of: LaunchIntroCoordinator.shared.fullVersionRequested) { _, requested in
            guard requested else { return }
            _ = LaunchIntroCoordinator.shared.consumeFullVersionRequest()
            isFinished = false
            mode = .full
            // A fresh, unstarted clock: LaunchIntroView itself starts it from the first instant
            // it actually renders a frame (see its TimelineView), not from here — so a delay
            // between this decision and that first frame is never silently absorbed into T=0.
            clock = LaunchIntroClock()
            LaunchIntroCoordinator.shared.setPlaying(true)
        }
        .onChange(of: scenePhase) { _, phase in
            LaunchIntroDecision.noteScenePhase(phase)
            if phase != .active, mode != .none, !isFinished { finish() }
        }
    }

    private func decideInitial() {
        guard !hasDecidedInitial else { return }
        hasDecidedInitial = true
        let decided = LaunchIntroDecision.decide(
            voiceOverRunning: voiceOverStatus,
            reduceMotion: systemReduceMotion,
            openedFromInvite: inviteInbox.code != nil
        )
        mode = decided
        guard decided != .none else { return }
        LaunchIntroCoordinator.shared.setPlaying(true)
        // The clock itself starts inside LaunchIntroView, from the first frame it actually
        // renders — not here. Starting it at decision time measured wall-clock time through
        // whatever startup work (SwiftData/CloudKit loading, etc.) still had to happen before
        // the first frame could paint, so on a slow cold launch the entire animation could
        // already be "over" by the time anything was ever on screen.
    }

    private func finish() {
        isFinished = true
        LaunchIntroCoordinator.shared.setPlaying(false)
    }
}
