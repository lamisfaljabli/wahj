//
//  LaunchPerformanceProbeTests.swift
//  WahjTests
//
//  2026-12-30 performance investigation: real wall-clock timing of the actual recompute()/
//  dueHabitIDs(for:)/on-disk store-load code, using 88 synthetic habits with multi-week history —
//  never Lamis's real account data. Measured on the physical iPhone (Release config): all three
//  together took well under 0.1 s, far short of the ~0.8 s freeze reported with Low Power Mode on —
//  so the calculation and store-load layers are not the bottleneck; see the investigation report
//  for what that leaves. Kept as a permanent regression guard (same pattern as
//  PerformanceProbeTests.swift): if one of these ever gets slow again, one of these budgets fails
//  loudly instead of quietly regressing into another unexplained freeze.
//

import Foundation
import SwiftData
import Testing
@testable import Wahj

@MainActor
struct LaunchPerformanceProbeTests {
    private let calendar = Calendar.current

    private func daysAgo(_ n: Int) -> Date {
        calendar.date(byAdding: .day, value: -n, to: calendar.startOfDay(for: .now))!
    }

    // 88 habits, created between 5 and 25 days ago (spanning the same ~23-day range the real
    // account's day strip showed), each with a plausible multi-day completion history — close to
    // the shape reported for the real 88-habit account, built from scratch, not her data.
    private func eightyEightHabitsWithHistory() -> (habits: [Habit], log: HabitLog) {
        var habits: [Habit] = []
        var log = HabitLog()
        for index in 0..<88 {
            let createdDaysAgo = 5 + (index % 21)   // 5...25 days ago
            let habit = Habit(name: "Habit \(index)", icon: "drop", days: Set(0...6),
                              reminderEnabled: false, reminderTime: .now, durationDays: 90,
                              dailyGoal: (index % 5 == 0) ? 8 : 1, createdAt: daysAgo(createdDaysAgo),
                              isDemo: false)
            habits.append(habit)
            // Completed on roughly 70% of its due days so far (not every single day, so the
            // Timeline/streak math has real branching to do, not a trivial all-completed shortcut).
            for daysBack in 1..<createdDaysAgo where daysBack % 3 != 0 {
                log.records.append(CompletionRecord(
                    habitID: habit.id, day: DayKey.key(for: daysAgo(daysBack)), constellationIndex: index % 14,
                    recordedAt: daysAgo(daysBack).addingTimeInterval(3600), isDemo: false))
            }
        }
        return (habits, log)
    }

    @Test func recomputeOnEightyEightHabitsWithHistory() {
        let (habits, log) = eightyEightHabitsWithHistory()
        let name = "wahj.tests.launchPerf.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { UserDefaults().removePersistentDomain(forName: name) }
        defaults.set(try? JSONEncoder().encode(log), forKey: "habitLog.v1")

        let start = Date.now
        // HabitStore(testHabits:defaults:) loads the log above and calls recompute() once, inside
        // its own init — the exact same recompute() the real activate()/checkForNewDay() path runs.
        let store = HabitStore(testHabits: habits, defaults: defaults)
        let constructSeconds = Date.now.timeIntervalSince(start)
        print("PERF: HabitStore init + one recompute() on 88 habits took \(String(format: "%.4f", constructSeconds)) s")

        let recomputeStart = Date.now
        store.checkForNewDay()   // the real cold-launch call: receiveCloudData + resetCounts + recompute() + showNextMissed()
        let checkForNewDaySeconds = Date.now.timeIntervalSince(recomputeStart)
        print("PERF: checkForNewDay() (recompute() + showNextMissed()) on 88 habits took \(String(format: "%.4f", checkForNewDaySeconds)) s")

        #expect(store.habits.count == 88)
        // Measured ~0.03 s and ~0.02 s respectively on-device; generous headroom, not a tight bound.
        #expect(constructSeconds < 0.3)
        #expect(checkForNewDaySeconds < 0.3)
    }

    @Test func dueHabitIDsOverTheRealDayStripRange() {
        let (habits, log) = eightyEightHabitsWithHistory()
        let name = "wahj.tests.launchPerf.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { UserDefaults().removePersistentDomain(forName: name) }
        defaults.set(try? JSONEncoder().encode(log), forKey: "habitLog.v1")
        let store = HabitStore(testHabits: habits, defaults: defaults)

        // Home's own range: from the earliest habit's createdAt to the end of this week.
        let dates = (0..<30).map { daysAgo($0) }

        let start = Date.now
        let dueByDate = store.dueHabitIDs(for: dates)
        let seconds = Date.now.timeIntervalSince(start)
        print("PERF: dueHabitIDs(for:) over 30 days x 88 habits took \(String(format: "%.4f", seconds)) s")

        // Twice per draw, as HomeView.days actually does (selectedDay + WeekDaysView).
        let startTwice = Date.now
        _ = store.dueHabitIDs(for: dates)
        _ = store.dueHabitIDs(for: dates)
        let secondsTwice = Date.now.timeIntervalSince(startTwice)
        print("PERF: dueHabitIDs(for:) called twice (one Home draw's worth) took \(String(format: "%.4f", secondsTwice)) s")

        #expect(dueByDate.count == 30)
        // Measured ~0.01 s and ~0.02 s respectively on-device; generous headroom, not a tight bound.
        #expect(seconds < 0.15)
        #expect(secondsTwice < 0.25)
    }

    // Isolates real on-disk SwiftData read cost (never CloudKit — local-only config, no production
    // container touched) from the pure in-memory calculation above: writes 88 synthetic habits +
    // history to an on-disk store, then closes it and opens a BRAND NEW container/BackgroundReader
    // against the same file, so the read below pays genuine disk I/O, the same way a real cold
    // launch's first touch of the store does — not whatever the writer's own context already cached.
    @Test func onDiskStoreLoadForEightyEightHabits() async throws {
        let (habits, log) = eightyEightHabitsWithHistory()
        let storeName = "wahj.tests.launchPerf.ondisk.\(UUID().uuidString)"
        let config = ModelConfiguration(storeName, schema: PersonalStore.schema, cloudKitDatabase: .none)
        let writeContainer = try ModelContainer(for: PersonalStore.schema, configurations: config)
        let writer = PersonalStore(owner: "perf-probe-owner", container: writeContainer)
        writer.save(habits: habits)
        writer.save(log: log)

        // A fresh container/reader against the same on-disk file — nothing from the writer's own
        // in-memory ModelContext carries over, so this is a genuine cold read from disk.
        let readContainer = try ModelContainer(for: PersonalStore.schema, configurations: config)
        let reader = PersonalStore.BackgroundReader(modelContainer: readContainer)
        let today = DayKey.key(for: .now)

        let start = Date.now
        let prefetch = await reader.prefetch(owner: "perf-probe-owner", today: today)
        let seconds = Date.now.timeIntervalSince(start)
        print("PERF: on-disk BackgroundReader.prefetch() for 88 habits took \(String(format: "%.4f", seconds)) s")

        #expect(prefetch.habits.count == 88)
        // Measured ~0.014 s on the physical device; a cold-started simulator's own disk I/O can
        // run several times slower for the same operation (observed ~0.38 s there) — this budget
        // is about catching a real regression (seconds, not fractions of one), not pinning down a
        // specific environment's exact I/O latency.
        #expect(seconds < 2.0)
    }
}
