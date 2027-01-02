//
//  RoutineReloadProfileTests.swift
//  WahjTests
//
//  2027-01-02 fix: Home's constellation card briefly flipped to a different (or blank)
//  constellation right after ordinary habit completions. Root cause: .NSPersistentStoreRemoteChange
//  fires for this device's own local SwiftData commits, not only genuine cross-device CloudKit
//  imports — so every routine completion's save was scheduling a reload (HabitStore's
//  scheduleCloudReload) that unconditionally reconciled the synced profile, including
//  selectedStarIndex, from whatever the store held at that moment. A routine local-change reload
//  must re-read habits/completions exactly as before, but must never touch the profile; only the
//  genuine app-foreground/restoration/sign-in paths still reconcile it.
//

import Foundation
import SwiftData
import Testing
@testable import Wahj

@MainActor
struct RoutineReloadProfileTests {
    private let owner = "reload-profile-owner"

    private func container() throws -> ModelContainer {
        let config = ModelConfiguration("reload-profile-test-\(UUID().uuidString)", schema: PersonalStore.schema,
                                        isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return try ModelContainer(for: PersonalStore.schema, configurations: config)
    }

    private func habit(_ name: String) -> Habit {
        Habit(name: name, icon: "drop", days: Set(0...6), reminderEnabled: false, reminderTime: .now,
              durationDays: 21, dailyGoal: 1, createdAt: .now, isDemo: false)
    }

    // A profile record as it would arrive from another device (or an earlier launch of this
    // one): the one field this test cares about is selectedStarIndex.
    private func insertProfile(_ shared: ModelContainer, selectedStarIndex: Int, at date: Date) throws {
        let context = ModelContext(shared)
        let profile = StoredProfile(owner: owner)
        profile.displayName = "Sara"
        profile.selectedStarIndex = selectedStarIndex
        profile.hasCompletedOnboarding = true
        profile.updatedAt = date
        context.insert(profile)
        try context.save()
    }

    private func setUp(deviceStar: Int, profileStar: Int) throws -> (HabitStore, UserDefaults, ModelContainer, String) {
        let name = "wahj.tests.reloadProfile.\(UUID().uuidString)"
        let container = try container()
        // The synced profile already disagrees with this device before the store is even built,
        // the same way a still-converging CloudKit round-trip would look from this device's side.
        try insertProfile(container, selectedStarIndex: profileStar, at: .now.addingTimeInterval(-60))
        let personal = PersonalStore(owner: owner, container: container)
        let defaults = UserDefaults(suiteName: name)!
        defaults.set(deviceStar, forKey: "selectedStarIndex")
        let store = HabitStore(testHabits: [habit("Read")], defaults: defaults, store: personal)
        return (store, defaults, container, name)
    }

    @Test func aRoutineLocalChangeReloadNeverTouchesSelectedStarIndex() throws {
        let (store, defaults, _, name) = try setUp(deviceStar: 1, profileStar: 4)
        defer { UserDefaults().removePersistentDomain(forName: name) }

        // The exact call scheduleCloudReload() makes after an ordinary habit completion's own
        // local SwiftData commit re-fires .NSPersistentStoreRemoteChange.
        store.receiveCloudData(.localChange)

        #expect(defaults.integer(forKey: "selectedStarIndex") == 1)   // unchanged
    }

    @Test func aRoutineLocalChangeReloadStillRereadsHabitsAndCompletions() throws {
        // Safeguard: the fix must not regress the actual reload behavior, only skip profile
        // reconciliation — a second device's completion must still show up.
        let (store, _, container, name) = try setUp(deviceStar: 0, profileStar: 0)
        defer { UserDefaults().removePersistentDomain(forName: name) }

        let other = PersonalStore(owner: owner, container: container)
        var log = HabitLog()
        log.records = [CompletionRecord(habitID: store.habits[0].id, day: DayKey.key(for: .now),
                                        constellationIndex: 0, recordedAt: .now, isDemo: nil)]
        other.save(log: log)

        store.receiveCloudData(.localChange)

        #expect(store.log.records.contains { $0.habitID == store.habits[0].id })
    }

    @Test func appForegroundReloadStillReconcilesTheProfile() throws {
        // The genuine path (checkForNewDay → .reload) must keep working exactly as before.
        let (store, defaults, _, name) = try setUp(deviceStar: 1, profileStar: 4)
        defer { UserDefaults().removePersistentDomain(forName: name) }

        store.receiveCloudData(.reload)

        #expect(defaults.integer(forKey: "selectedStarIndex") == 4)   // reconciled
    }

    // Locks in the wiring decision itself (scheduleCloudReload uses .localChange, not .reload),
    // without needing a real 500ms-debounced NSPersistentStoreRemoteChange notification in a test.
    @Test func scheduleCloudReloadUsesLocalChangeNotReload() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Lamis/HabitStore.swift"), encoding: .utf8)
        let start = try #require(source.range(of: "private func scheduleCloudReload()"))
        let end = try #require(source.range(of: "\n    }", range: start.upperBound..<source.endIndex))
        let body = source[start.upperBound..<end.lowerBound]
        #expect(body.contains("receiveCloudData(.localChange)"))
        #expect(!body.contains("receiveCloudData(.reload)"))
    }
}
