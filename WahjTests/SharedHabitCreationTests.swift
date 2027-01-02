//
//  SharedHabitCreationTests.swift
//  WahjTests
//
//  Regression coverage for the 2027-01-02 fix: "ابدأ عادة مع صديقة" used to make the creator pick
//  one of their own personal habits (or add one via the normal Add Habit flow) and then LINK that
//  existing record to the journey — so the "shared" habit was literally a personal habit with a
//  flag flipped on it. It must instead create a brand-new, independent record, exactly like a
//  joiner already gets via HabitStore.addSharedHabit() (Shared/SharedJourneys.swift's accept()).
//

import Foundation
import SwiftData
import Testing
@testable import Wahj

@MainActor
struct SharedHabitCreationTests {
    private func store(_ habits: [Habit]) throws -> (HabitStore, String) {
        let name = "wahj.tests.sharedHabitCreation.\(UUID().uuidString)"
        let config = ModelConfiguration(name, schema: PersonalStore.schema,
                                        isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: PersonalStore.schema, configurations: config)
        let personal = PersonalStore(owner: "shared-habit-owner", container: container)
        let defaults = UserDefaults(suiteName: name)!
        let habitStore = HabitStore(testHabits: habits, defaults: defaults, store: personal)
        return (habitStore, name)
    }

    @Test func addSharedHabitCreatesAnIndependentRecordEvenWithAnIdenticalPersonalHabit() throws {
        let personalHabit = Habit(name: "قراءة", icon: "book", days: Set(0...6),
                                  reminderEnabled: true, reminderTime: .now, durationDays: 21, dailyGoal: 1)
        let (store, name) = try self.store([personalHabit])
        defer { UserDefaults().removePersistentDomain(forName: name) }

        store.addSharedHabit(title: "قراءة", icon: "book", days: Set(0...6), journeyID: "J1")

        #expect(store.habits.count == 2, "the shared habit must be a new row, not a flag on the existing one")
        let personal = try #require(store.habits.first { $0.id == personalHabit.id })
        #expect(personal.sharedJourneyID == nil, "the pre-existing personal habit must be untouched")
        let shared = try #require(store.habit(forJourney: "J1"))
        #expect(shared.id != personalHabit.id)
        #expect(shared.reminderEnabled == false, "shared habits never get a personal reminder")
    }

    // Source check (createJourney() calls the real Firestore SDK, so its Firestore half isn't
    // independently unit-testable here — same category as acceptTransaction()/isFull()). Confirms
    // the creator's path now matches the joiner's: addSharedHabit(), never linkHabit() on an
    // existing habit.
    @Test func createJourneyUsesAddSharedHabitNotLinkHabit() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Shared/SharedJourneys.swift"), encoding: .utf8)
        let start = try #require(source.range(of: "func createJourney(for habit: Habit"))
        let end = try #require(source.range(of: "\n    }", range: start.upperBound..<source.endIndex))
        let body = source[start.upperBound..<end.lowerBound]
        #expect(body.contains("store?.addSharedHabit("))
        #expect(!body.contains("store?.linkHabit("))
    }
}
