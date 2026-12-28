//
//  HabitCompletionTests.swift
//  WahjTests
//
//  The completion rules on the real HabitStore (in memory, never saved): a habit set to once a
//  day completes on one tap, same as before; a habit set to several times a day needs that many
//  real taps, with real partial progress in between (Lamis, 2026-12-28: a single tap used to
//  jump straight to the full goal, which didn't match what the times-per-day picker promises).
//  Tapping an already-done habit undoes its most recent tap. Each completed day is 5 points
//  regardless of its daily goal, and the monthly restore forgives the whole missed day for every
//  habit that was due on it.
//

import Foundation
import Testing
@testable import Wahj

@MainActor
struct HabitCompletionTests {
    private let calendar = Calendar.current

    private func daysAgo(_ n: Int) -> Date {
        calendar.date(byAdding: .day, value: -n, to: calendar.startOfDay(for: .now))!
    }

    private func habit(_ name: String, timesPerDay: Int, createdDaysAgo: Int = 1,
                       days: Set<Int> = Set(0...6)) -> Habit {
        Habit(name: name, icon: "drop", days: days, reminderEnabled: true, reminderTime: .now,
              durationDays: 21, dailyGoal: timesPerDay, createdAt: daysAgo(createdDaysAgo), isDemo: true)
    }

    private func points(_ store: HabitStore) -> Int {
        store.constellations.points.reduce(0, +) + store.constellations.surplus
    }

    private func todayRecords(_ store: HabitStore) -> Int {
        let key = DayKey.key(for: .now)
        return store.log.records.filter { $0.day == key }.count
    }

    private func freshDefaults() -> (UserDefaults, String) {
        let name = "wahj.tests.habitcompletion.\(UUID().uuidString)"
        return (UserDefaults(suiteName: name)!, name)
    }

    @Test func oneTapCompletesAOncePerDayHabit() {
        let journal = habit("Journal", timesPerDay: 1)
        let store = HabitStore(previewHabits: [journal])
        store.toggleDone(journal)
        #expect(store.isCompleted(journal, on: .now))
        #expect(store.habits[0].isDoneToday)
        #expect(todayRecords(store) == 1)
        #expect(points(store) == HabitProgress.pointsPerCompletion)
    }

    @Test func secondTapUndoesToday() {
        let journal = habit("Journal", timesPerDay: 1)
        let store = HabitStore(previewHabits: [journal])
        store.toggleDone(journal)
        store.toggleDone(store.habits[0])
        #expect(!store.isCompleted(journal, on: .now))
        #expect(!store.habits[0].isDoneToday)
        #expect(todayRecords(store) == 0)
        #expect(points(store) == 0)
    }

    // A habit set to several times a day needs that many real taps: it isn't done, and nothing
    // is recorded, until the last one — this is the behavior Lamis asked to fix (2026-12-28).
    @Test func aHabitWithEightTimesADayNeedsEightTaps() {
        let water = habit("Water", timesPerDay: 8)
        let store = HabitStore(previewHabits: [water])
        for count in 1...7 {
            store.toggleDone(store.habits[0])
            #expect(store.habits[0].todayCount == count)
            #expect(!store.habits[0].isDoneToday)
            #expect(todayRecords(store) == 0)
        }
        store.toggleDone(store.habits[0])
        #expect(store.habits[0].isDoneToday)
        #expect(store.isCompleted(water, on: .now))
        #expect(todayRecords(store) == 1)
        #expect(points(store) == HabitProgress.pointsPerCompletion)
    }

    // Tapping an already-done multi-time habit undoes only the most recent tap, dropping it back
    // into partial progress rather than resetting the whole day.
    @Test func undoOnAMultiTimeHabitStepsBackByOneNotToZero() {
        let water = habit("Water", timesPerDay: 8)
        let store = HabitStore(previewHabits: [water])
        for _ in 1...8 { store.toggleDone(store.habits[0]) }
        #expect(store.habits[0].isDoneToday)

        store.toggleDone(store.habits[0])
        #expect(store.habits[0].todayCount == 7)
        #expect(!store.habits[0].isDoneToday)
        #expect(todayRecords(store) == 0)
        #expect(points(store) == 0)
    }

    // Times per day never changes the points: one completion a day, 5 points each, however many
    // taps the goal itself needed to get there.
    @Test func pointsDoNotDependOnTimesPerDay() {
        let journal = habit("Journal", timesPerDay: 1)
        let water = habit("Water", timesPerDay: 20)
        let store = HabitStore(previewHabits: [journal, water])
        store.toggleDone(journal)
        for _ in 1...20 { store.toggleDone(store.habits[1]) }
        #expect(todayRecords(store) == 2)
        #expect(points(store) == 2 * HabitProgress.pointsPerCompletion)
    }

    // Finishing a journey (duration reached) can be restarted the same way "start a new streak"
    // already works for a missed day (HabitStore.restart): today the journey starts again from
    // zero, but every point already earned from the finished run stays (Lamis, 2026-12-28 — the
    // finish alert and My Habits' completed section both call this now instead of leaving someone
    // to discover that raising Edit's duration number silently reopens the journey).
    @Test func restartingAFinishedHabitResetsItsJourneyButKeepsItsPoints() {
        let water = Habit(name: "Water", icon: "drop", days: Set(0...6), reminderEnabled: false,
                          reminderTime: .now, durationDays: 3, dailyGoal: 1, createdAt: daysAgo(5), isDemo: true)
        var log = HabitLog()
        for n in [3, 2, 1] {
            log.records.append(CompletionRecord(habitID: water.id, day: DayKey.key(for: daysAgo(n)),
                                                constellationIndex: 0, recordedAt: daysAgo(n), isDemo: true))
        }
        let (defaults, _) = freshDefaults()
        defaults.set(try? JSONEncoder().encode(log), forKey: "habitLog.v1")
        let store = HabitStore(testHabits: [water], defaults: defaults)
        #expect(store.habits[0].isFinished)
        #expect(store.habits[0].completedDays == 3)
        let pointsBeforeRestart = points(store)
        #expect(pointsBeforeRestart == 3 * HabitProgress.pointsPerCompletion)

        store.restart(store.habits[0])

        #expect(!store.habits[0].isFinished)
        #expect(store.habits[0].completedDays == 0)
        #expect(points(store) == pointsBeforeRestart)   // the finished run's points are never removed
    }

    // One restore forgives the most recent missed day for every habit due on it; an older
    // missed day and a habit that wasn't due that day are untouched.
    @Test func restoreForgivesTheWholeMissedDay() throws {
        let yesterday = daysAgo(1)
        let notYesterday = Set(0...6).subtracting([Habit.dayIndex(of: yesterday)])
        let read = habit("Read", timesPerDay: 2, createdDaysAgo: 3)
        let water = habit("Water", timesPerDay: 8, createdDaysAgo: 3)
        let walk = habit("Walk", timesPerDay: 1, createdDaysAgo: 3, days: notYesterday)
        let store = HabitStore(previewHabits: [read, water, walk])
        try #require(store.canUseSaver)
        #expect(store.saverDate.map { calendar.isDate($0, inSameDayAs: yesterday) } == true)

        store.useSaver(read)

        let yKey = DayKey.key(for: yesterday)
        let forgiven = Set(store.log.forgiven.filter { $0.day == yKey }.map(\.habitID))
        #expect(forgiven == [read.id, water.id])
        #expect(!store.log.forgiven.contains { $0.day == DayKey.key(for: daysAgo(2)) })
        #expect(store.log.records.isEmpty)   // forgiving adds no completions or points
    }
}
