//
//  MultiCompletionScoringTests.swift
//  WahjTests
//
//  2026-12-29: progressive scoring for habits with a high daily target (e.g. 20 times/day) —
//  4/20 = 1 point, 8/20 = 2, 12/20 = 3, 16/20 = 4, 20/20 = 5 (HabitProgress.progressiveBonus,
//  folded into HabitStore.recompute()'s `inProgress` list). Replaces the earlier all-or-nothing
//  design (confirmed correct on its own terms, then superseded by this explicit requirement) —
//  the flat 5-points-at-full-completion CompletionRecord path underneath is unchanged; these bonus
//  points are never persisted on their own, only ever recomputed from today's own tap count.
//

import Foundation
import SwiftData
import Testing
@testable import Wahj

@MainActor
struct MultiCompletionScoringTests {
    private func store(_ habits: [Habit]) throws -> (HabitStore, PersonalStore, String) {
        let name = "wahj.tests.multiCompletion.\(UUID().uuidString)"
        let config = ModelConfiguration(name, schema: PersonalStore.schema,
                                        isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: PersonalStore.schema, configurations: config)
        let personal = PersonalStore(owner: "multi-completion-owner", container: container)
        let defaults = UserDefaults(suiteName: name)!
        let habitStore = HabitStore(testHabits: habits, defaults: defaults, store: personal)
        return (habitStore, personal, name)
    }

    private func habit(_ name: String, dailyGoal: Int) -> Habit {
        Habit(name: name, icon: "drop", days: Set(0...6), reminderEnabled: false, reminderTime: .now,
              durationDays: 21, dailyGoal: dailyGoal, createdAt: .now, isDemo: false)
    }

    @Test func pointsClimbTheLadderAtEachQuarterOfA20TimesADayGoal() throws {
        let (store, _, name) = try self.store([habit("Walk laps", dailyGoal: 20)])
        defer { UserDefaults().removePersistentDomain(forName: name) }

        let expected = [0: 0, 4: 1, 8: 2, 12: 3, 16: 4, 20: 5]
        for tap in 1...20 {
            store.toggleDone(store.habits[0])
            if let points = expected[tap] {
                #expect(store.constellations.total == points, "tap \(tap) of 20 should read \(points) points")
            }
        }
        #expect(store.habits[0].isDoneToday)
    }

    @Test func pointsNeverExceedFiveEvenMidLadder() throws {
        let (store, _, name) = try self.store([habit("Walk laps", dailyGoal: 20)])
        defer { UserDefaults().removePersistentDomain(forName: name) }

        for tap in 1...19 {
            store.toggleDone(store.habits[0])
            #expect(store.constellations.total <= HabitProgress.pointsPerCompletion, "tap \(tap) of 20")
        }
    }

    @Test func tappingPastTheGoalNeverAddsMorePoints() throws {
        let (store, _, name) = try self.store([habit("Walk laps", dailyGoal: 20)])
        defer { UserDefaults().removePersistentDomain(forName: name) }

        for _ in 1...20 { store.toggleDone(store.habits[0]) }
        let afterGoal = store.constellations.total
        #expect(afterGoal == HabitProgress.pointsPerCompletion)

        // Past the goal, canLogToday is false: further taps on the same control do nothing (the
        // checkbox now reads as "done" and the next tap undoes it instead — covered below), but
        // a direct logOnce call (e.g. a stray duplicate event) must never double-award either.
        store.logOnce(store.habits[0])
        #expect(store.constellations.total == afterGoal)
        #expect(store.habits[0].todayCount == 20)
    }

    @Test func undoingFromFullCompletionDropsBackToTheLadderValueForOneFewerTap() throws {
        let (store, _, name) = try self.store([habit("Walk laps", dailyGoal: 20)])
        defer { UserDefaults().removePersistentDomain(forName: name) }

        for _ in 1...20 { store.toggleDone(store.habits[0]) }
        #expect(store.constellations.total == HabitProgress.pointsPerCompletion)

        store.toggleDone(store.habits[0])   // the 20th tap's own checkbox now undoes the day
        #expect(!store.habits[0].isDoneToday)
        #expect(store.habits[0].todayCount == 19)
        // 19/20 of the ladder: floor(19/20 * 5) = 4, not 0 — undoing one tap off a finished day
        // reverses exactly the one tap's worth of progress, not the whole day's points.
        #expect(store.constellations.total == 4)
    }

    @Test func undoingContinuesBackDownTheLadder() throws {
        let (store, _, name) = try self.store([habit("Walk laps", dailyGoal: 20)])
        defer { UserDefaults().removePersistentDomain(forName: name) }

        for _ in 1...8 { store.toggleDone(store.habits[0]) }
        #expect(store.constellations.total == 2)   // 8/20

        // Below the goal, toggleDone always logs forward (it only undoes a day that's done);
        // undoOnce is the direct decrement, same one `toggleDone` itself would use once done.
        for _ in 1...4 { store.undoOnce(store.habits[0]) }   // back down to 4
        #expect(store.habits[0].todayCount == 4)
        #expect(store.constellations.total == 1)

        for _ in 1...4 { store.undoOnce(store.habits[0]) }   // back down to 0
        #expect(store.habits[0].todayCount == 0)
        #expect(store.constellations.total == 0)
    }

    @Test func reopeningTheAppNeverReAwardsOrLosesTodaysProgressivePoints() throws {
        let (store, personalStore, name) = try self.store([habit("Walk laps", dailyGoal: 20)])
        defer { UserDefaults().removePersistentDomain(forName: name) }

        for _ in 1...12 { store.toggleDone(store.habits[0]) }
        #expect(store.constellations.total == 3)

        // Simulate relaunch: a fresh HabitStore reloading the same account's data. The bonus is
        // recomputed from today's own stored tap count, not from a separate saved ledger, so it
        // can't duplicate or drift on reload.
        let reloaded = store.habits
        let relaunched = HabitStore(testHabits: reloaded, defaults: UserDefaults(suiteName: name)!,
                                   store: personalStore)
        #expect(relaunched.constellations.total == 3)
        #expect(relaunched.habits[0].todayCount == 12)
    }

    @Test func reopeningAfterFullCompletionNeverReAwardsTheSameDay() throws {
        let (store, personalStore, name) = try self.store([habit("Walk laps", dailyGoal: 20)])
        defer { UserDefaults().removePersistentDomain(forName: name) }

        for _ in 1...20 { store.toggleDone(store.habits[0]) }
        #expect(store.constellations.total == HabitProgress.pointsPerCompletion)

        let reloaded = store.habits
        let relaunched = HabitStore(testHabits: reloaded, defaults: UserDefaults(suiteName: name)!,
                                   store: personalStore)
        #expect(relaunched.constellations.total == HabitProgress.pointsPerCompletion)
        #expect(relaunched.habits[0].todayCount == 20)
    }

    // A single-tap habit (dailyGoal 1, the common case) must behave exactly as before: this isn't
    // a new or conflicting scoring system, just the existing one confirmed for the goal=1 case too
    // — a goal-1 habit never sits between 0 and its own goal, so the ladder never applies to it.
    @Test func aOrdinaryOnceADayHabitStillAwardsNormally() throws {
        let (store, _, name) = try self.store([habit("Read", dailyGoal: 1)])
        defer { UserDefaults().removePersistentDomain(forName: name) }

        store.toggleDone(store.habits[0])
        #expect(store.habits[0].isDoneToday)
        #expect(store.constellations.total == HabitProgress.pointsPerCompletion)
    }

    @Test func aDifferentDailyTargetFollowsItsOwnLadder() throws {
        // dailyGoal 10: 2/10 = 1, 4/10 = 2, 6/10 = 3, 8/10 = 4, 10/10 = 5.
        let (store, _, name) = try self.store([habit("Stretch", dailyGoal: 10)])
        defer { UserDefaults().removePersistentDomain(forName: name) }

        let expected = [2: 1, 4: 2, 6: 3, 8: 4, 10: 5]
        for tap in 1...10 {
            store.toggleDone(store.habits[0])
            if let points = expected[tap] {
                #expect(store.constellations.total == points, "tap \(tap) of 10 should read \(points) points")
            }
        }
    }

    @Test func twoInProgressHabitsBothContributeTheirOwnLadderPoints() throws {
        let (store, _, name) = try self.store([habit("Walk laps", dailyGoal: 20), habit("Read", dailyGoal: 1)])
        defer { UserDefaults().removePersistentDomain(forName: name) }

        for _ in 1...8 { store.toggleDone(store.habits[0]) }   // 8/20 = 2 points, not yet done
        #expect(store.constellations.total == 2)

        store.toggleDone(store.habits[1])   // Read finishes immediately: +5
        #expect(store.constellations.total == 7)
    }

    // 2026-12-30: regression test for the Timeline-reuse refactor (HabitStore.recompute() now
    // builds one HabitProgress.Timeline per habit and reuses it for appStreak, bestAppStreak and
    // showNextMissed() instead of each rebuilding its own from the full log). Deliberately combines
    // everything that refactor touches in one store: a multi-times-per-day habit mid-ladder today,
    // real historical completion records spanning several days, and a second habit that genuinely
    // missed a day — then drives it through checkForNewDay(), exactly the call a cold launch makes.
    // Every expected number below was hand-traced against HabitProgress's own rules, independently
    // of the refactor, so a wrong result here means the reuse changed something, not just that the
    // test assumes the refactor's own output.
    @Test func checkForNewDayAgreesOnPerHabitAppWideAndMissedResultsWithHistoryAndALadderHabit() throws {
        let calendar = Calendar.current
        func daysAgo(_ n: Int) -> Date { calendar.date(byAdding: .day, value: -n, to: calendar.startOfDay(for: .now))! }

        let goal = Habit(name: "Walk laps", icon: "drop", days: Set(0...6), reminderEnabled: false,
                         reminderTime: .now, durationDays: 21, dailyGoal: 20, createdAt: daysAgo(2), isDemo: false)
        let miss = Habit(name: "Stretch", icon: "figure.walk", days: Set(0...6), reminderEnabled: false,
                         reminderTime: .now, durationDays: 21, dailyGoal: 1, createdAt: daysAgo(2), isDemo: false)

        var log = HabitLog()
        // goal: completed both day -2 and day -1 (its own clean 2-day streak so far).
        log.records.append(CompletionRecord(habitID: goal.id, day: DayKey.key(for: daysAgo(2)), constellationIndex: 0,
                                            recordedAt: daysAgo(2).addingTimeInterval(3600), isDemo: false))
        log.records.append(CompletionRecord(habitID: goal.id, day: DayKey.key(for: daysAgo(1)), constellationIndex: 0,
                                            recordedAt: daysAgo(1).addingTimeInterval(3600), isDemo: false))
        // miss: completed day -2, but missed day -1 — the genuine gap showNextMissed() must find,
        // and the one that zeroes the shared app-wide streak.
        log.records.append(CompletionRecord(habitID: miss.id, day: DayKey.key(for: daysAgo(2)), constellationIndex: 0,
                                            recordedAt: daysAgo(2).addingTimeInterval(3600), isDemo: false))

        let name = "wahj.tests.timelineReuse.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { UserDefaults().removePersistentDomain(forName: name) }
        defaults.set(try? JSONEncoder().encode(log), forKey: "habitLog.v1")

        let store = HabitStore(testHabits: [goal, miss], defaults: defaults)
        for _ in 1...12 { store.logOnce(store.habits[0]) }   // goal: 12/20 today, ladder = 3, still not done

        store.checkForNewDay()   // the refactored path: recompute()'s Timelines are reused by showNextMissed()

        #expect(store.habits.first { $0.id == goal.id }?.streakCount == 2)
        #expect(store.habits.first { $0.id == goal.id }?.completedDays == 2)
        #expect(store.habits.first { $0.id == miss.id }?.streakCount == 0)
        #expect(store.habits.first { $0.id == miss.id }?.completedDays == 1)

        // History (3 completed days x 5) + today's in-progress ladder bonus for goal (12/20 = 3).
        #expect(store.constellations.total == 18)

        // miss's single gap zeroes the live app streak; the best historical run (both habits
        // completed together, two days ago) is still 1.
        #expect(store.appStreak == 0)
        #expect(store.bestAppStreak == 1)

        // Only `miss` actually missed a day; `goal`'s gap-free history means no entry for it.
        #expect(store.missedSummary?.habits.map(\.id) == [miss.id])
    }
}
