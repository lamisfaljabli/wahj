//
//  StreakRestoreTests.swift
//  WahjTests
//
//  The monthly restore forgives a whole missed DAY: every habit that was due and not done
//  that day, in one use. Once a month, never twice for the same day, and still restored after
//  a relaunch. Uses a store that saves to a throwaway UserDefaults (never iCloud).
//

import Foundation
import Testing
@testable import Wahj

@MainActor
struct StreakRestoreTests {
    private let calendar = Calendar.current

    private func daysAgo(_ n: Int) -> Date {
        calendar.date(byAdding: .day, value: -n, to: calendar.startOfDay(for: .now))!
    }

    private func habit(_ name: String, createdDaysAgo: Int = 4) -> Habit {
        Habit(name: name, icon: "drop", days: Set(0...6), reminderEnabled: false, reminderTime: .now,
              durationDays: 21, dailyGoal: 1, createdAt: daysAgo(createdDaysAgo), isDemo: true)
    }

    private func freshDefaults() -> (UserDefaults, String) {
        let name = "wahj.tests.restore.\(UUID().uuidString)"
        return (UserDefaults(suiteName: name)!, name)
    }

    private func forgiven(_ store: HabitStore, on day: Date) -> [UUID] {
        let key = DayKey.key(for: day)
        return store.log.forgiven.filter { $0.day == key }.map(\.habitID)
    }

    @Test func oneRestoreForgivesEveryHabitMissedThatDay() throws {
        let (defaults, name) = freshDefaults(); defer { UserDefaults().removePersistentDomain(forName: name) }
        let habits = [habit("Read"), habit("Water"), habit("Walk")]
        let store = HabitStore(testHabits: habits, defaults: defaults)
        try #require(store.canUseSaver)

        store.useSaver(habits[0])

        #expect(Set(forgiven(store, on: daysAgo(1))) == Set(habits.map(\.id)))
        #expect(store.log.records.isEmpty)                 // forgiving adds no completions or points
        #expect(defaults.object(forKey: "lastStreakSaverDate") != nil)   // one monthly use recorded
    }

    @Test func monthlyLimitAllowsTwoRestoresThenBlocksAThird() throws {
        let (defaults, name) = freshDefaults(); defer { UserDefaults().removePersistentDomain(forName: name) }
        // createdDaysAgo: 4 (the default) misses daysAgo(3), (2) and (1) — three missed days,
        // so the free allowance (two) can be used up while one older day is still left missed.
        let habits = [habit("Read"), habit("Water")]
        let store = HabitStore(testHabits: habits, defaults: defaults)

        store.useSaver(habits[0])
        #expect(store.canUseSaver)                                 // one of two used, one left
        store.useSaver(habits[1])
        #expect(!store.canUseSaver)                                // both of this month's restores used

        #expect(Set(forgiven(store, on: daysAgo(1))) == Set(habits.map(\.id)))
        #expect(Set(forgiven(store, on: daysAgo(2))) == Set(habits.map(\.id)))

        // The oldest missed day is still missed: it can't be restored this month.
        let before = store.log.forgiven.count
        store.useSaver(habits[0])
        #expect(store.log.forgiven.count == before)
        #expect(forgiven(store, on: daysAgo(3)).isEmpty)
    }

    @Test func theSameDayIsNeverRestoredTwice() {
        let (defaults, name) = freshDefaults(); defer { UserDefaults().removePersistentDomain(forName: name) }
        let habits = [habit("Read"), habit("Water")]
        let store = HabitStore(testHabits: habits, defaults: defaults)
        store.useSaver(habits[0])
        store.useSaver(habits[0])
        store.useSaver(habits[1])
        let ids = forgiven(store, on: daysAgo(1))
        #expect(ids.count == habits.count)                 // one entry per habit, no duplicates
        #expect(Set(ids).count == ids.count)
    }

    // B4 (final work order): restoreStreak() appends the forgiven day, then immediately calls
    // hasMissedDay(_:) (with no `timelines:` argument, so it must build fresh rather than reuse
    // anything stale) before its own final recompute(). If it ever read an old Timeline there,
    // the just-forgiven day would still show as missed right after the restore.
    @Test func restoreStreakNeverReadsAStaleTimeline() throws {
        let (defaults, name) = freshDefaults(); defer { UserDefaults().removePersistentDomain(forName: name) }
        // createdDaysAgo: 2 misses exactly one day (daysAgo(1)) — the single, unambiguous day
        // this restore should forgive.
        let habits = [habit("Read", createdDaysAgo: 2)]
        let store = HabitStore(testHabits: habits, defaults: defaults)
        try #require(store.canUseSaver)
        try #require(store.streakRestoreDay != nil)

        store.restoreStreak()

        #expect(forgiven(store, on: daysAgo(1)) == [habits[0].id])
        // If restoreStreak() had read a stale Timeline right after forgiving the day, this would
        // still report the habit as missed on daysAgo(1) and the card would reopen for it.
        #expect(store.missedSummary == nil)
    }

    @Test func restoredDayAndMonthlyUseSurviveARelaunch() {
        let (defaults, name) = freshDefaults(); defer { UserDefaults().removePersistentDomain(forName: name) }
        let habits = [habit("Read"), habit("Water")]
        let store = HabitStore(testHabits: habits, defaults: defaults)
        store.useSaver(habits[0])
        store.useSaver(habits[0])   // uses both of this month's restores

        // A new store reading the same saved data, as after relaunching the app.
        let relaunched = HabitStore(testHabits: habits, defaults: defaults)
        #expect(Set(forgiven(relaunched, on: daysAgo(1))) == Set(habits.map(\.id)))
        #expect(Set(forgiven(relaunched, on: daysAgo(2))) == Set(habits.map(\.id)))
        #expect(!relaunched.canUseSaver)
    }
}
