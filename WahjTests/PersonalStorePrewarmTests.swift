//
//  PersonalStorePrewarmTests.swift
//  WahjTests
//
//  PersonalStore.prewarm() (2026-12-29): touches the real, CloudKit-backed `container` off the
//  main actor as early as launch allows, so HabitStore.activate()'s later, @MainActor use of it
//  doesn't pay that one-time setup cost during the launch intro. Not covered here: the actual
//  timing win (needs a real device, per this project's existing convention) — only that calling
//  it is safe, from any actor, any number of times, and never disturbs the real container's
//  one-container-per-process guarantee.
//

import Testing
@testable import Wahj

struct PersonalStorePrewarmTests {
    @Test func prewarmingFromABackgroundTaskNeverCrashes() async {
        await Task.detached(priority: .utility) {
            PersonalStore.prewarm()
        }.value
    }

    @Test func prewarmingIsSafeToCallManyTimesConcurrently() async {
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<20 {
                group.addTask(priority: .utility) { PersonalStore.prewarm() }
            }
        }
    }

    // `container` is a `static let`: whichever caller (prewarm, or later PersonalStore(owner:))
    // touches it first, every later touch — from any actor — gets that exact same instance back.
    @MainActor
    @Test func prewarmedContainerIsTheSameInstanceTheMainActorLaterUses() async {
        await Task.detached(priority: .utility) { PersonalStore.prewarm() }.value
        let first = PersonalStore.container
        let second = PersonalStore.container
        #expect(first != nil || second == nil)   // both nil, or both the same non-nil container
        #expect(first === second || (first == nil && second == nil))
    }
}
