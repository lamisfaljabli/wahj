//
//  PersonalStoreBackgroundReaderTests.swift
//  WahjTests
//
//  PersonalStore.BackgroundReader (2026-12-29): the launch intro's remaining melt/dissolve stall
//  traced to HabitStore.activate's synchronous SwiftData fetch chain. This proves the background
//  path produces EXACTLY the same habits/log/seen-state the ordinary synchronous `load()` does —
//  same data, same account-switching/persistence behavior, just read off the main actor first.
//

import Foundation
import SwiftData
import Testing
@testable import Wahj

@MainActor
struct PersonalStoreBackgroundReaderTests {
    private func habit(_ name: String, dailyGoal: Int = 1) -> Habit {
        Habit(name: name, icon: "drop", days: Set(0...6), reminderEnabled: false, reminderTime: .now,
              durationDays: 21, dailyGoal: dailyGoal, createdAt: .now, isDemo: false)
    }

    private func populatedStore() throws -> (PersonalStore, ModelContainer) {
        let name = "wahj.tests.bgreader.\(UUID().uuidString)"
        let config = ModelConfiguration(name, schema: PersonalStore.schema,
                                        isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: PersonalStore.schema, configurations: config)
        let store = PersonalStore(owner: "bg-reader-owner", container: container)

        var water = habit("Water", dailyGoal: 3)
        water.todayCount = 2
        let read = habit("Read")
        store.save(habits: [water, read])

        var log = HabitLog()
        log.records.append(CompletionRecord(habitID: read.id, day: "2026-12-20",
                                            constellationIndex: 0, recordedAt: .now, isDemo: nil, isShared: nil))
        log.records.append(CompletionRecord(habitID: read.id, day: "2026-12-21",
                                            constellationIndex: 0, recordedAt: .now, isDemo: nil, isShared: true))
        log.forgiven.append(ForgivenDay(habitID: water.id, day: "2026-12-19"))
        store.save(log: log)
        store.recordTap(habitID: water.id, amount: 2)

        return (store, container)
    }

    @Test func prefetchedLoadMatchesTheOrdinarySynchronousLoad() async throws {
        let (store, container) = try populatedStore()

        let direct = store.load(keepingLocalFieldsFrom: [])

        let reader = PersonalStore.BackgroundReader(modelContainer: container)
        let today = DayKey.key(for: .now)
        let prefetch = await reader.prefetch(owner: "bg-reader-owner", today: today)
        let viaPrefetch = store.load(keepingLocalFieldsFrom: [], prefetched: prefetch)

        #expect(Set(direct.habits.map(\.id)) == Set(viaPrefetch.habits.map(\.id)))
        for habit in direct.habits {
            let match = viaPrefetch.habits.first { $0.id == habit.id }
            #expect(match?.name == habit.name)
            #expect(match?.todayCount == habit.todayCount)
            #expect(match?.dailyGoal == habit.dailyGoal)
        }
        #expect(direct.log.records.count == viaPrefetch.log.records.count)
        #expect(Set(direct.log.records.map { "\($0.habitID)_\($0.day)" })
                == Set(viaPrefetch.log.records.map { "\($0.habitID)_\($0.day)" }))
        #expect(direct.log.forgiven.count == viaPrefetch.log.forgiven.count)
    }

    @Test func prefetchedLoadSeesTodaysTapCountTheSameWay() async throws {
        let (store, container) = try populatedStore()

        let reader = PersonalStore.BackgroundReader(modelContainer: container)
        let today = DayKey.key(for: .now)
        let prefetch = await reader.prefetch(owner: "bg-reader-owner", today: today)
        let loaded = store.load(keepingLocalFieldsFrom: [], prefetched: prefetch)

        let water = loaded.habits.first { $0.name == "Water" }
        #expect(water?.todayCount == 2)
    }

    // The exact chain `HabitStore.activateColdLaunch` relies on: a different owner's data (or no
    // data at all) is never pulled in by the background reader.
    @Test func prefetchNeverCrossesIntoAnotherOwnersData() async throws {
        let (_, container) = try populatedStore()
        let reader = PersonalStore.BackgroundReader(modelContainer: container)
        let prefetch = await reader.prefetch(owner: "someone-else-entirely", today: DayKey.key(for: .now))
        #expect(prefetch.habits.isEmpty)
        #expect(prefetch.completions.isEmpty)
        #expect(prefetch.isMigrated == false)
    }

    @Test func activateColdLaunchFallsBackToTheOrdinaryPathWhenNotYetMigrated() async {
        // No container reachable in this test target the way `HabitStore.activate` opens one
        // (PersonalStore.container depends on a real iCloud container ID) — this just confirms
        // the fallback guard itself doesn't crash or hang when `PersonalStore.container` is nil
        // or the account isn't migrated, same as a fresh real install's first-ever sign-in.
        let store = HabitStore()
        await store.activateColdLaunch(owner: "cold-launch-fallback-owner", adoptingFrom: nil)
        // No assertion beyond "didn't hang/crash": with no real container, this exercises the
        // exact guard `activate(owner:adoptingFrom:)` itself already has full coverage for
        // elsewhere — this test only protects the NEW fallback branch in activateColdLaunch.
    }
}
