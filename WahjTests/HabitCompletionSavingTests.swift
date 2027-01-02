//
//  HabitCompletionSavingTests.swift
//  WahjTests
//
//  One checkbox tap used to trigger several redundant SwiftData commits of the whole habits
//  array (todayCount mutation, lastLogDate mutation, recompute's own reassignment each fired
//  the `habits` didSet independently) on top of the tap's own StoredTap/completion writes.
//  HabitStore.batchingSaves first collapsed those into exactly one `save(habits:)` per user
//  action; 2027-01-02's lag investigation found that single remaining save was itself always a
//  no-op (a completion tap only ever changes fields PersonalStore.save(habits:) doesn't
//  persist — see its own comment), yet still cost a full, synchronous StoredHabit fetch on
//  every tap for nothing. toggleDone now skips it entirely (batchingSaves(persisting: false)).
//  These tests lock in the (now zero) habits-array save count and confirm points/streak/history
//  still land correctly — that part never depended on the habits-array save in the first place.
//

import Foundation
import SwiftData
import Testing
@testable import Wahj

@MainActor
struct HabitCompletionSavingTests {
    private func habit(_ name: String, dailyGoal: Int = 1) -> Habit {
        Habit(name: name, icon: "drop", days: Set(0...6), reminderEnabled: false, reminderTime: .now,
              durationDays: 21, dailyGoal: dailyGoal, createdAt: .now, isDemo: false)
    }

    private func store(_ habits: [Habit]) throws -> (HabitStore, PersonalStore, String) {
        let name = "wahj.tests.completionSaving.\(UUID().uuidString)"
        let config = ModelConfiguration(name, schema: PersonalStore.schema,
                                        isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: PersonalStore.schema, configurations: config)
        let personal = PersonalStore(owner: "completion-owner", container: container)
        let defaults = UserDefaults(suiteName: name)!
        let habitStore = HabitStore(testHabits: habits, defaults: defaults, store: personal)
        return (habitStore, personal, name)
    }

    @Test func aCompletionTapNeverSavesTheHabitsArray() throws {
        // Nothing a completion tap changes (todayCount, lastLogDate) is a field
        // PersonalStore.save(habits:) persists, so there's nothing for it to do here — the
        // fetch-and-find-no-changes round trip batchingSaves(persisting: false) now skips
        // was pure waste on every tap, not a real write.
        let (store, personal, name) = try store([habit("Read")])
        defer { UserDefaults().removePersistentDomain(forName: name) }
        personal.habitSaveCallCount = 0   // ignore the constructor's own initial save

        let read = store.habits[0]
        store.toggleDone(read)

        #expect(store.habits[0].isDoneToday)
        #expect(personal.habitSaveCallCount == 0)
    }

    @Test func undoingACompletionAlsoNeverSavesTheHabitsArray() throws {
        let (store, personal, name) = try store([habit("Read")])
        defer { UserDefaults().removePersistentDomain(forName: name) }
        store.toggleDone(store.habits[0])   // complete it first
        personal.habitSaveCallCount = 0

        store.toggleDone(store.habits[0])   // undo

        #expect(!store.habits[0].isDoneToday)
        #expect(personal.habitSaveCallCount == 0)
    }

    @Test func aMultiTapGoalNeverSavesTheHabitsArrayEither() throws {
        // Three taps needed; none of them ever need the habits-array save, same as a single tap.
        let (store, personal, name) = try store([habit("Water", dailyGoal: 3)])
        defer { UserDefaults().removePersistentDomain(forName: name) }
        personal.habitSaveCallCount = 0

        store.toggleDone(store.habits[0])
        #expect(personal.habitSaveCallCount == 0)
        #expect(store.habits[0].todayCount == 1 && !store.habits[0].isDoneToday)

        store.toggleDone(store.habits[0])
        #expect(personal.habitSaveCallCount == 0)
        #expect(store.habits[0].todayCount == 2 && !store.habits[0].isDoneToday)

        store.toggleDone(store.habits[0])
        #expect(personal.habitSaveCallCount == 0)
        #expect(store.habits[0].todayCount == 3 && store.habits[0].isDoneToday)
    }

    @Test func pointsStreakAndHistorySurviveTheBatchedSave() throws {
        // Functional correctness, not just the call count: completing still logs today, gives
        // the constellation its points, and starts a one-day streak, exactly as before batching.
        let (store, _, name) = try store([habit("Read")])
        defer { UserDefaults().removePersistentDomain(forName: name) }

        store.toggleDone(store.habits[0])

        #expect(store.habits[0].isDoneToday)
        #expect(store.habits[0].streak == 1)
        #expect(store.log.records.contains { $0.habitID == store.habits[0].id })
        #expect(store.constellations.total > 0)

        // Undo removes the completion and the streak, same as always.
        store.toggleDone(store.habits[0])
        #expect(!store.habits[0].isDoneToday)
        #expect(store.habits[0].streak == 0)
        #expect(!store.log.records.contains { $0.habitID == store.habits[0].id })
    }

    @Test func theDelayBeforeTheRowMovesIsShortEnoughToReadAsOneMotion() throws {
        // HomeHabitOrder.moveDelay must stay well under the checkbox fill's own 0.3s spring, or
        // the reorder reads as a second, separate action instead of the tail of the same one.
        #expect(HomeHabitOrder.moveDelay < .milliseconds(300))
    }
}
