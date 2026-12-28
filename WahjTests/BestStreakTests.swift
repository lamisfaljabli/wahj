//
//  BestStreakTests.swift
//  WahjTests
//
//  The progress recap's "best streak ever" (Lamis/StatsView.swift, UX audit finding #7):
//  HabitProgress.bestStreak/bestAppStreak remember the longest run reached, even after it's
//  since been broken — unlike the ordinary, current-only streak the rest of the app already uses.
//

import Foundation
import Testing
@testable import Wahj

@MainActor
struct BestStreakTests {
    private let calendar = Calendar.current

    private func daysAgo(_ n: Int) -> Date {
        calendar.date(byAdding: .day, value: -n, to: calendar.startOfDay(for: .now))!
    }

    private func freshDefaults() -> UserDefaults {
        UserDefaults(suiteName: "wahj.tests.beststreak.\(UUID().uuidString)")!
    }

    @Test func aFreshAccountHasNoBestStreak() {
        let water = Habit(name: "Water", icon: "drop", days: Set(0...6), reminderEnabled: false,
                          reminderTime: .now, durationDays: 365, dailyGoal: 1, createdAt: daysAgo(10), isDemo: true)
        let store = HabitStore(previewHabits: [water])
        #expect(store.bestAppStreak == 0)
    }

    @Test func aBrokenStreakIsStillRememberedAsTheBest() {
        let water = Habit(name: "Water", icon: "drop", days: Set(0...6), reminderEnabled: false,
                          reminderTime: .now, durationDays: 365, dailyGoal: 1, createdAt: daysAgo(10), isDemo: true)
        var log = HabitLog()
        // A five-day run, ending four days ago; the three most recent days are missed entirely.
        for n in [9, 8, 7, 6, 5] {
            log.records.append(CompletionRecord(habitID: water.id, day: DayKey.key(for: daysAgo(n)),
                                                constellationIndex: 0, recordedAt: daysAgo(n), isDemo: true))
        }
        let defaults = freshDefaults()
        defaults.set(try? JSONEncoder().encode(log), forKey: "habitLog.v1")
        let store = HabitStore(testHabits: [water], defaults: defaults)

        #expect(store.appStreak == 0)        // today (and yesterday, etc.) were never done
        #expect(store.bestAppStreak == 5)    // but the five-day run still counts as the best
    }

    @Test func anOngoingStreakIsItsOwnBest() {
        let water = Habit(name: "Water", icon: "drop", days: Set(0...6), reminderEnabled: false,
                          reminderTime: .now, durationDays: 365, dailyGoal: 1, createdAt: daysAgo(10), isDemo: true)
        var log = HabitLog()
        for n in [3, 2, 1, 0] {
            log.records.append(CompletionRecord(habitID: water.id, day: DayKey.key(for: daysAgo(n)),
                                                constellationIndex: 0, recordedAt: daysAgo(n), isDemo: true))
        }
        let defaults = freshDefaults()
        defaults.set(try? JSONEncoder().encode(log), forKey: "habitLog.v1")
        let store = HabitStore(testHabits: [water], defaults: defaults)

        #expect(store.appStreak == 4)
        #expect(store.bestAppStreak == 4)
    }

    @Test func aLongerEarlierRunBeatsTheCurrentShorterOne() {
        let water = Habit(name: "Water", icon: "drop", days: Set(0...6), reminderEnabled: false,
                          reminderTime: .now, durationDays: 365, dailyGoal: 1, createdAt: daysAgo(20), isDemo: true)
        var log = HabitLog()
        for n in [18, 17, 16, 15, 14, 13, 12] { // a seven-day run, long since broken
            log.records.append(CompletionRecord(habitID: water.id, day: DayKey.key(for: daysAgo(n)),
                                                constellationIndex: 0, recordedAt: daysAgo(n), isDemo: true))
        }
        for n in [1, 0] { // a shorter, still-ongoing two-day run
            log.records.append(CompletionRecord(habitID: water.id, day: DayKey.key(for: daysAgo(n)),
                                                constellationIndex: 0, recordedAt: daysAgo(n), isDemo: true))
        }
        let defaults = freshDefaults()
        defaults.set(try? JSONEncoder().encode(log), forKey: "habitLog.v1")
        let store = HabitStore(testHabits: [water], defaults: defaults)

        #expect(store.appStreak == 2)
        #expect(store.bestAppStreak == 7)
    }
}
