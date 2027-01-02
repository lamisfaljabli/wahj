//
//  LaunchIntroTests.swift
//  WahjTests
//
//  The launch intro's decision tree (handoff section 2 — first match wins), the "seen" key, and
//  the account-matched snapshot. Not covered here: the Canvas drawing itself (LaunchIntroView) or
//  real-device timing/performance — those need an actual run, not a unit test.
//

import Foundation
import Testing
@testable import Wahj

// B3 (final work order): same root cause as GoogleAuthIdentityTests.swift's own comment —
// this suite's tests share process-wide static state (LaunchIntroDecision.decided,
// LaunchIntroCoordinator.shared.fullVersionRequested) and a plain NSLock around some of them
// wasn't actually stopping Swift Testing's scheduler from running this suite's tests
// concurrently. `.serialized` fixes it at the source (Swift Testing's own scheduler), not a
// side-channel lock.
@Suite(.serialized)
@MainActor
struct LaunchIntroTests {
    private func freshDefaults() -> UserDefaults {
        UserDefaults(suiteName: "wahj.tests.launchintro.\(UUID().uuidString)")!
    }

    // MARK: Section 2 — first match wins

    @Test func voiceOverAlwaysWinsEvenWithOtherFlagsSet() {
        LaunchIntroDecision.resetForTesting()
        let mode = LaunchIntroDecision.decide(voiceOverRunning: true, reduceMotion: true, openedFromInvite: true)
        #expect(mode == .none)
    }

    @Test func invitesSuppressTheIntroEvenWithoutVoiceOver() {
        LaunchIntroDecision.resetForTesting()
        let mode = LaunchIntroDecision.decide(voiceOverRunning: false, reduceMotion: false, openedFromInvite: true)
        #expect(mode == .none)
    }

    @Test func reduceMotionPlaysTheTwoFadesWhenNothingElseApplies() {
        LaunchIntroDecision.resetForTesting()
        let mode = LaunchIntroDecision.decide(voiceOverRunning: false, reduceMotion: true, openedFromInvite: false)
        #expect(mode == .reduceMotion)
    }

    // Both tests below touch the real UserDefaults.standard keys AppIdentity/HabitStore always
    // read (there's no isolated instance to inject) — the same lock WahjTests/GoogleAuthIdentityTests.swift
    // and WahjTests/LaunchIntroTests.swift's own snapshot tests already share, so a concurrently
    // running suite can never interleave with this one's sign-in/onboarding setup.
    @Test func anOrdinaryFreshLaunchByAReturningOnboardedAccountGetsTheShortVersion() {
        SharedIdentityDefaultsLock.lock.lock()
        defer { SharedIdentityDefaultsLock.lock.unlock() }
        LaunchIntroDecision.resetForTesting()
        UserDefaults.standard.set(true, forKey: AppIdentity.withoutAccountKey)
        UserDefaults.standard.removeObject(forKey: AppIdentity.appleUserKey)
        UserDefaults.standard.removeObject(forKey: AppIdentity.googleUserKey)
        HabitStore.accountDefaults(for: AppIdentity.localOwner).set(true, forKey: "hasCompletedOnboarding")
        defer {
            UserDefaults.standard.set(false, forKey: AppIdentity.withoutAccountKey)
            HabitStore.accountDefaults(for: AppIdentity.localOwner).removeObject(forKey: "hasCompletedOnboarding")
        }
        let mode = LaunchIntroDecision.decide(voiceOverRunning: false, reduceMotion: false, openedFromInvite: false)
        #expect(mode == .short)
    }

    // Nobody signed in at all, guest not chosen — experience 1, the welcome launch.
    @Test func noIdentityAtAllGetsTheWelcomeVersion() {
        SharedIdentityDefaultsLock.lock.lock()
        defer { SharedIdentityDefaultsLock.lock.unlock() }
        LaunchIntroDecision.resetForTesting()
        UserDefaults.standard.set(false, forKey: AppIdentity.withoutAccountKey)
        UserDefaults.standard.removeObject(forKey: AppIdentity.appleUserKey)
        UserDefaults.standard.removeObject(forKey: AppIdentity.googleUserKey)
        let mode = LaunchIntroDecision.decide(voiceOverRunning: false, reduceMotion: false, openedFromInvite: false)
        #expect(mode == .welcome)
    }

    // An identity exists but hasn't finished onboarding yet: no intro (the closest safe match to
    // the clarification's "quiet sky, then fade to onboarding, no orbit" — see LaunchIntro.swift's
    // own note on this scope decision).
    @Test func anIdentityThatHasNotFinishedOnboardingGetsNoIntro() {
        SharedIdentityDefaultsLock.lock.lock()
        defer { SharedIdentityDefaultsLock.lock.unlock() }
        LaunchIntroDecision.resetForTesting()
        UserDefaults.standard.set(true, forKey: AppIdentity.withoutAccountKey)
        UserDefaults.standard.removeObject(forKey: AppIdentity.appleUserKey)
        UserDefaults.standard.removeObject(forKey: AppIdentity.googleUserKey)
        HabitStore.accountDefaults(for: AppIdentity.localOwner).removeObject(forKey: "hasCompletedOnboarding")
        defer { UserDefaults.standard.set(false, forKey: AppIdentity.withoutAccountKey) }
        let mode = LaunchIntroDecision.decide(voiceOverRunning: false, reduceMotion: false, openedFromInvite: false)
        #expect(mode == .none)
    }

    @Test func theDecisionIsCachedForTheWholeProcessOnceMade() {
        SharedIdentityDefaultsLock.lock.lock()
        defer { SharedIdentityDefaultsLock.lock.unlock() }
        LaunchIntroDecision.resetForTesting()
        UserDefaults.standard.set(true, forKey: AppIdentity.withoutAccountKey)
        HabitStore.accountDefaults(for: AppIdentity.localOwner).set(true, forKey: "hasCompletedOnboarding")
        defer {
            UserDefaults.standard.set(false, forKey: AppIdentity.withoutAccountKey)
            HabitStore.accountDefaults(for: AppIdentity.localOwner).removeObject(forKey: "hasCompletedOnboarding")
        }
        let first = LaunchIntroDecision.decide(voiceOverRunning: false, reduceMotion: false, openedFromInvite: false)
        // Even if conditions would now suggest something else, the same process keeps its answer
        // (handoff: "a static flag... because changing language rebuilds ContentView").
        let second = LaunchIntroDecision.decide(voiceOverRunning: true, reduceMotion: true, openedFromInvite: true)
        #expect(first == .short)
        #expect(second == .short)
    }

    @Test func fullVersionRequestedBeforeDecidingWinsOverTheOrdinaryShortVersion() {
        LaunchIntroDecision.resetForTesting()
        LaunchIntroCoordinator.shared.requestFullVersion()
        let mode = LaunchIntroDecision.decide(voiceOverRunning: false, reduceMotion: false, openedFromInvite: false)
        #expect(mode == .full)
    }

    @Test func aConsumedFullVersionRequestDoesNotFireTwice() {
        LaunchIntroCoordinator.shared.requestFullVersion()
        #expect(LaunchIntroCoordinator.shared.consumeFullVersionRequestForTesting() == true)
        #expect(LaunchIntroCoordinator.shared.consumeFullVersionRequestForTesting() == false)
    }

    // MARK: The "seen" key (first entry, per account)

    @Test func fullIntroIsNotMarkedSeenByDefault() {
        let defaults = freshDefaults()
        #expect(!LaunchIntroFullSeen.hasSeen(defaults))
    }

    @Test func markingSeenSticksForThatAccountsDefaultsOnly() {
        let a = freshDefaults(), b = freshDefaults()
        LaunchIntroFullSeen.markSeen(a)
        #expect(LaunchIntroFullSeen.hasSeen(a))
        #expect(!LaunchIntroFullSeen.hasSeen(b))
    }

    // MARK: The snapshot — only trusted for the account it was saved for

    // Both tests below touch the real UserDefaults.standard keys AppIdentity itself always
    // reads/writes (there's no isolated instance to inject) — the same keys
    // WahjTests/GoogleAuthIdentityTests.swift touches. Swift Testing runs different suites'
    // tests concurrently by default, so without this shared lock the two suites could stomp on
    // each other's sign-in state mid-test (2026-12-30: traced an intermittent failure to exactly
    // this race, not to a real defect in either AppIdentity or LaunchIntroSnapshot).

    @Test func aSnapshotForADifferentAccountIsNotUsed() {
        SharedIdentityDefaultsLock.lock.lock()
        defer { SharedIdentityDefaultsLock.lock.unlock() }
        LaunchIntroSnapshot.clear()
        UserDefaults.standard.removeObject(forKey: AppIdentity.appleUserKey)
        UserDefaults.standard.removeObject(forKey: AppIdentity.googleUserKey)
        UserDefaults.standard.set(false, forKey: AppIdentity.withoutAccountKey)
        LaunchIntroSnapshot(owner: "apple-someone-else", constellationIndex: 3, points: 40, hasHabits: true).save()
        #expect(LaunchIntroSnapshot.forCurrentAccount() == nil)
        LaunchIntroSnapshot.clear()
    }

    @Test func aSnapshotForTheLikelySignedInAccountIsUsed() {
        SharedIdentityDefaultsLock.lock.lock()
        defer { SharedIdentityDefaultsLock.lock.unlock() }
        LaunchIntroSnapshot.clear()
        UserDefaults.standard.removeObject(forKey: AppIdentity.googleUserKey)
        UserDefaults.standard.set(false, forKey: AppIdentity.withoutAccountKey)
        UserDefaults.standard.set("abc123", forKey: AppIdentity.appleUserKey)
        let owner = AppIdentity.owner(forAppleUser: "abc123")
        LaunchIntroSnapshot(owner: owner, constellationIndex: 5, points: 60, hasHabits: true).save()
        let loaded = LaunchIntroSnapshot.forCurrentAccount()
        #expect(loaded?.constellationIndex == 5)
        #expect(loaded?.points == 60)
        LaunchIntroSnapshot.clear()
        UserDefaults.standard.removeObject(forKey: AppIdentity.appleUserKey)
    }

    // 2026-12-30 evaluation, second pass: Home decides whether to show the card by whether a
    // real habit exists (`hasRealHabits` in Lujain/lujainbgview.swift), never by points — an
    // account with one habit and 0 points still gets Home's card and capsule. The snapshot's
    // `hasHabits` is what the intro must follow instead of `points > 0`.
    @Test func oneRealHabitWithZeroPointsStillReportsHasHabits() {
        let habit = Habit(name: "Water", icon: "drop", days: Set(0...6), reminderEnabled: false,
                          reminderTime: .now, durationDays: 21, dailyGoal: 1, createdAt: .now, isDemo: false)
        // No completion recorded anywhere — 0 points — and still true: habits existing, not
        // points, is what must decide whether the intro's no-habits ending applies.
        #expect(HabitStore.hasRealHabits(in: [habit]))
    }

    @Test func demoHabitsAloneDoNotCountAsRealHabits() {
        let demo = Habit(name: "Sample", icon: "drop", days: Set(0...6), reminderEnabled: false,
                         reminderTime: .now, durationDays: 21, dailyGoal: 1, createdAt: .now, isDemo: true)
        #expect(!HabitStore.hasRealHabits(in: [demo]))
        #expect(!HabitStore.hasRealHabits(in: []))
    }
}
