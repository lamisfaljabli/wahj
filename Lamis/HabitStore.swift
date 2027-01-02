import SwiftUI
import UserNotifications
import CoreData   // .NSPersistentStoreRemoteChange (SwiftData's iCloud sync runs on Core Data)
import WidgetKit  // reloadTimelines after writeWidgetSnapshot() (Shared/WidgetSnapshot.swift)

// A single habit the user is tracking.
// `dailyGoal` is how many times per day (e.g. drink water 15 times),
// `todayCount` is how many times they've logged it today.
struct Habit: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var icon: String
    var days: Set<Int>          // 0 = Saturday ... 6 = Friday
    var reminderEnabled: Bool
    var reminderTime: Date
    var durationDays: Int
    var dailyGoal: Int
    var todayCount = 0
    var completedDays = 0
    var lastLogDate: Date?

    // Used to detect missed days. Optional so older saved habits still load.
    var createdAt: Date? = .now
    var lastCompletedDate: Date?
    var previousCompletedDate: Date?   // restored when today's completion is undone
    var lastResolvedDate: Date?        // last time a missed day was handled
    // Optional so habits saved before these existed still load.
    var favorite: Bool?
    var streakCount: Int?              // completed days in a row (reset by "start a new streak")
    // The constellation chosen on the star selection screen when the habit was created.
    var constellationIndex: Int?
    // Set by "start a new streak": the journey counts again from this day.
    var journeyStartDate: Date?
    // Days completed before the completion log existed (imported from older data).
    var baselineCompletedDays: Int?
    // Example habits for previews only, never part of a real account.
    var isDemo: Bool?
    // The friends journey (CloudKit journey id) this habit is shared in, if any.
    var sharedJourneyID: String?

    var isFavorite: Bool { favorite ?? false }
    var streak: Int { streakCount ?? 0 }

    var isDoneToday: Bool { todayCount >= dailyGoal }
    var isFinished: Bool { completedDays >= durationDays }
    var isScheduledToday: Bool { days.contains(Habit.dayIndex(of: .now)) }
    var canLogToday: Bool { isScheduledToday && !isFinished && !isDoneToday }
    var todayProgress: Double { Double(todayCount) / Double(max(dailyGoal, 1)) }

    // Converts a date to our day index (0 = Saturday ... 6 = Friday).
    // Calendar weekdays are 1 = Sunday ... 7 = Saturday, so `% 7` maps Saturday to 0.
    static func dayIndex(of date: Date) -> Int {
        Calendar.current.component(.weekday, from: date) % 7
    }
}

extension Habit: ProgressTrackable {
    var isDemoData: Bool { isDemo ?? false }
}

// Holds all habits and the completion log for the signed-in account and saves
// them in SwiftData (synced through the user's private iCloud database; the old
// per-account UserDefaults is still written for rollback). Points, unlocked constellations and streaks are always
// recomputed from the log, so undoing a completion can't leave stale points.
@Observable
final class HabitStore {
    var habits: [Habit] = [] {
        didSet {
            guard canPersist else { return }
            if isBatchingSaves { pendingSaveAfterBatch = true } else { save() }
        }
    }
    // One user action (a completion tap, an edit) can mutate `habits` several times in a row —
    // each mutation used to trigger its own full SwiftData commit and UserDefaults re-encode,
    // even though only the FINAL state after all of them ever needed to be persisted. Wrapping
    // such an action in `batchingSaves` collapses that down to exactly one save at the end; the
    // persisted result is identical, only the redundant in-between writes are skipped.
    @ObservationIgnored private var isBatchingSaves = false
    @ObservationIgnored private var pendingSaveAfterBatch = false

    // `persisting: false` (toggleDone's own use, 2027-01-02 lag investigation): a plain
    // completion tap/undo only ever changes todayCount, lastLogDate, and recompute()'s own
    // completedDays/streakCount/lastCompletedDate — none of which PersonalStore.save(habits:)
    // actually writes (see its copy(), which only tracks durable config fields; day-to-day
    // progress is always recomputed fresh from StoredTap/StoredCompletion on load, never stored
    // on StoredHabit itself). So this save was a guaranteed-empty `context.hasChanges == false`
    // commit every single time — but getting there still meant a full, synchronous StoredHabit
    // fetch on the main thread, on every tap, for nothing. Skipping it here removes that dead
    // work without skipping anything that ever actually persisted; the completion itself still
    // saves normally right after, via addCompletion/removeCompletion's own saveLog().
    private func batchingSaves(persisting: Bool = true, _ body: () -> Void) {
        let alreadyBatching = isBatchingSaves
        isBatchingSaves = true
        body()
        guard !alreadyBatching else { return }
        isBatchingSaves = false
        if pendingSaveAfterBatch {
            pendingSaveAfterBatch = false
            if persisting { save() }
        }
    }
    // True only while a signed-in account's data is loaded.
    @ObservationIgnored private var canPersist = false
    @ObservationIgnored private var includeDemo = false
    @ObservationIgnored private var defaults: UserDefaults = .standard

    // The account whose data is loaded ("apple-…" or "local", see AppIdentity; nil when signed out).
    private(set) var accountID: String?
    private(set) var log = HabitLog()

    // Computed from the log by recompute().
    private(set) var constellations = HabitProgress.Constellations()
    private(set) var appStreak = 0
    // The longest streak ever reached, for the progress recap only (Lamis/StatsView.swift).
    private(set) var bestAppStreak = 0
    // The real current day (not the day selected in the UI).
    private(set) var today = Calendar.current.startOfDay(for: .now)

    // Told when today's completion of a shared habit is added or removed
    // (habit after recompute, day key, done). Set by JourneyService.
    @ObservationIgnored var completionObserver: ((Habit, String, Bool) -> Void)?

    // Told when a shared habit is deleted, so JourneyService can leave its journey:
    // deleting the habit here alone never touches CloudKit, which otherwise keeps the
    // person an active member forever (still shared on, still cheered). Set by JourneyService.
    @ObservationIgnored var sharedHabitDeletionObserver: ((Habit) -> Void)?

    // The name chosen during onboarding, for this account.
    // Empty once signed out, so the previous account's name never shows.
    var displayName: String { canPersist ? defaults.string(forKey: "displayName") ?? "" : "" }

    // The "missed habit" screen: every habit that missed a day, shown once together (the
    // monthly restore and "start a new streak" act on all of them), not one screen per habit.
    struct MissedSummary: Identifiable, Equatable {
        let habits: [Habit]
        // Stable for the same set of habits, so reopening the app doesn't show the screen again.
        var id: String { habits.map(\.id.uuidString).joined(separator: ",") }
    }
    var missedSummary: MissedSummary?
    // Set when a habit reaches its full duration, to show a congratulations alert.
    var justFinished: Habit?
    // Missed habits the user closed with X button; asked again next time the app opens.
    private var skippedMissedIDs: Set<UUID> = []

    private let storageKey = "savedHabits.v2"
    private let logKey = "habitLog.v1"
    private let saverKey = "lastStreakSaverDate"
    // Each use this calendar month, kept alongside saverKey (which old code/tests still read as
    // a plain "has this account used it at all" marker) — this is what the actual cap counts.
    private let saverUsesKey = "streakSaverMonthlyUses"

    // Nothing is loaded until an account signs in; see activate(account:).
    init() {
        UNUserNotificationCenter.current().delegate = ReminderPresenter.shared
    }

    // For SwiftUI previews only: example habits, marked as demo, never saved.
    init(previewHabits: [Habit]) {
        includeDemo = true
        habits = previewHabits
        recompute()
    }

    // For tests only: like the preview store (no iCloud, no notifications), but it saves to,
    // and when created reads from, the given UserDefaults, so saving and a relaunch can be tested.
    init(testHabits: [Habit], defaults: UserDefaults) {
        includeDemo = true
        canPersist = true
        self.defaults = defaults
        habits = testHabits
        log = loadLog()
        recompute()
    }

    // Tests only: the same, also saving to the given store (in memory, never iCloud).
    convenience init(testHabits: [Habit], defaults: UserDefaults, store: PersonalStore) {
        self.init(testHabits: testHabits, defaults: defaults)
        sync = store
        save()
    }

    static var preview: HabitStore { HabitStore(previewHabits: samples) }

    // For previews only: the first constellation just got full, to watch the
    // completion celebration in «سمائي».
    static var previewFinishedConstellation: HabitStore {
        let store = HabitStore(previewHabits: samples)
        let calendar = DayKey.calendar()
        let needed = HabitProgress.pointsPerConstellation / HabitProgress.pointsPerCompletion

        store.log.records = (1...needed).map { daysAgo in
            let date = calendar.date(byAdding: .day, value: -daysAgo, to: .now) ?? .now
            return CompletionRecord(
                habitID: samples[0].id,
                day: DayKey.key(for: date, calendar: calendar),
                constellationIndex: 0,
                recordedAt: date,
                isDemo: true
            )
        }
        store.recompute()
        return store
    }

    // MARK: - Accounts

    // Each account keeps its data in its own UserDefaults suite.
    // One shared instance per account, so settings written by sync are seen by @AppStorage right away.
    @MainActor private static var defaultsCache: [String: UserDefaults] = [:]
    @MainActor static func accountDefaults(for accountID: String) -> UserDefaults {
        if let cached = defaultsCache[accountID] { return cached }
        // suiteName only returns nil for the app's own bundle ID or the global domain.
        let defaults = UserDefaults(suiteName: "wahj.account.\(accountID)")!
        defaultsCache[accountID] = defaults
        return defaults
    }

    // The account's SwiftData storage (Lamis/Persistence/PersonalStore.swift).
    // nil if it couldn't be opened; the old storage below is then used on its own.
    @ObservationIgnored private var sync: PersonalStore?

    // True while a new device is still receiving the account's data (nothing stored yet,
    // iCloud sync on), so a returning user isn't shown onboarding meanwhile (SignedInRootView
    // shows the restoring spinner). Always ends: Lamis/AccountRestoration.swift.
    private(set) var isRestoringAccount = false
    @ObservationIgnored private var restoration = AccountRestoration()
    // The account's personal data couldn't sync for a reason the person can fix (full iCloud
    // storage); nil once sync is fine, or before any problem has been seen. Scoped to the signed-in
    // account (cleared in activate(account:)) and to personal sync only — Friends' own sync problems
    // already show through JourneyService.syncError (Shared/SharedJourneys.swift).
    private(set) var personalSyncIssue: PersonalSyncIssue?
    @ObservationIgnored private var restorationTimeout: Task<Void, Never>?
    @ObservationIgnored private var restorationStartedAt = Date.distantPast

    func finishedRestoringAccount() {
        settleRestoration(.downloadFinished)
    }

    // Moves the restoration on. When profile writes are released, the restored profile is
    // applied to this device first, and only then are this device's settings saved to it.
    private func settleRestoration(_ event: AccountRestoration.Event) {
        let wasHolding = restoration.holdsProfileWrites
        let noteAction = restoration.handle(event)
        if isRestoringAccount != restoration.isWaiting { isRestoringAccount = restoration.isWaiting }
        if !restoration.isWaiting { restorationTimeout?.cancel(); restorationTimeout = nil }
        // The note was written when the wait began; it goes only if the profile came meanwhile.
        if noteAction == .clear { sync?.clearProvisionalProfile() }
        if wasHolding, !restoration.holdsProfileWrites, let store = sync {
            store.applyProfile(to: defaults)
            store.saveProfile(from: defaults)
        }
    }

    // Opens the account's SwiftData storage. The first time, it imports the old storage
    // after writing a backup file; until that import is verified the old storage stays in use.
    // `prefetch` (2026-12-29): only ever non-nil from `activateColdLaunch`, which has already
    // confirmed `store.isMigrated` itself before reading anything else in the background — so
    // the one-time import-from-old-storage branch below is correctly skipped whenever a prefetch
    // is present, never because of a race or a stale read.
    private func openPersonalStore(for accountID: String, prefetch: PersonalStore.PersonalStorePrefetch? = nil) {
        guard let store = PersonalStore(owner: accountID) else { return }
        #if DEBUG
        startRestoreDelay()
        #endif
        if prefetch == nil, !store.isMigrated {
            var settings: [String: String] = [:]
            for key in ["displayName", "hasCompletedOnboarding", "selectedStarIndex", saverKey] {
                if let value = defaults.object(forKey: key) { settings[key] = "\(value)" }
            }
            guard PersonalStore.writeBackup(owner: accountID, habits: habits, log: log, settings: settings) != nil,
                  store.importFromOldStorage(habits: habits, log: log,
                                             saverDate: defaults.object(forKey: saverKey) as? Date) else { return }
        }
        let loaded = prefetch.map { store.load(keepingLocalFieldsFrom: habits, prefetched: $0) }
            ?? store.load(keepingLocalFieldsFrom: habits)
        habits = loaded.habits + habits.filter(\.isDemoData)
        log = loaded.log
        sync = store
        // Listening first: from here on no iCloud event can be missed (one that happened
        // before is caught up below from what PersonalStore recorded).
        observeCloudChanges()
        // Nothing stored yet and iCloud on: this may be a returning user whose data is still
        // arriving. Wait for it (spinner) and don't write this device's settings to the profile
        // until then, so they can't replace the account's synced name and look. The note goes
        // on the device now, so it survives the app being closed before the wait ends.
        if AccountRestoration.needsRestore(isSyncing: PersonalStore.isSyncing, hasAccountData: store.hasAccountData) {
            restorationStartedAt = .now
            if restoration.start() == .begin { store.beginProvisionalProfile(since: restorationStartedAt) }
            isRestoringAccount = true
            restorationTimeout = Task { [weak self] in
                try? await Task.sleep(for: AccountRestoration.timeout)
                guard !Task.isCancelled else { return }
                self?.settleRestoration(.timedOut)
            }
            // iCloud already finished setting up (failed) or downloading before we listened.
            if PersonalStore.lastSetup?.succeeded == false || PersonalStore.lastImport != nil {
                receiveCloudData(.downloadFinished)
            }
        } else if store.isProvisional() {
            // A previous launch's wait ended without the profile (e.g. timed out, then closed):
            // apply what the account has first, then save this device's settings.
            store.applyProfile(to: defaults)
            store.saveProfile(from: defaults)
        } else {
            store.saveProfile(from: defaults)
        }
        store.applyProfile(to: defaults)
    }

    // Opens `owner`'s data. The first time, it adopts `previous` (data from before Sign in with Apple, or
    // the "local" data on this device): that account is imported (with its backup) and its
    // records and settings move to `owner`. The previous account's old storage is kept.
    func activate(owner: String, adoptingFrom previous: String?) {
        if let previous, previous != owner,
           let target = PersonalStore(owner: owner), !target.isMigrated {
            activate(account: previous)   // imports + backs up the previous account if needed
            if let source = sync, source.isMigrated, source.reassign(to: owner) {
                let from = Self.accountDefaults(for: previous)
                let to = Self.accountDefaults(for: owner)
                for key in ["displayName", "hasCompletedOnboarding", "selectedStarIndex", "sky.celebrated.v1",
                            "sky.lastSeenPoints.v1", storageKey, logKey, saverKey, saverUsesKey]
                where to.object(forKey: key) == nil {
                    if let value = from.object(forKey: key) { to.set(value, forKey: key) }
                }
            }
            activate(account: nil)
        }
        activate(account: owner)
    }

    // MARK: - iCloud changes

    @ObservationIgnored private var cloudObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var reloadTask: Task<Void, Never>?
    @ObservationIgnored private var profileTask: Task<Void, Never>?

    // Another device's changes arrive through iCloud into the store: re-read them.
    // Settings changed on this device are mirrored into the synced profile.
    private func observeCloudChanges() {
        cloudObservers.forEach(NotificationCenter.default.removeObserver)
        cloudObservers = [
            NotificationCenter.default.addObserver(forName: .NSPersistentStoreRemoteChange, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.scheduleCloudReload() }
            },
            NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.scheduleProfileSave() }
            },
            // The first iCloud download (import) finished, or sync couldn't be set up: whatever
            // the account has is here now, so the restoring wait ends (it never hangs on a failure).
            NotificationCenter.default.addObserver(forName: NSPersistentCloudKitContainer.eventChangedNotification,
                                                   object: nil, queue: .main) { [weak self] note in
                guard let event = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                        as? NSPersistentCloudKitContainer.Event, event.endDate != nil else { return }
                let type = event.type, succeeded = event.succeeded
                MainActor.assumeIsolated {
                    guard let self, let store = self.sync else { return }
                    // Export and import are the events that actually move personal data; a fresh
                    // one succeeding means whatever was wrong before (e.g. full iCloud storage)
                    // no longer is. A failure sets it only when it's something the person can fix.
                    if type == .export || type == .import {
                        if let issue = PersonalSyncIssue.classify(event.error) {
                            self.personalSyncIssue = issue
                        } else if succeeded {
                            self.personalSyncIssue = nil
                        }
                    }
                    if type == .export, succeeded { store.noteProfileUploaded() }
                    // A download finished, or sync couldn't be set up (no download will come).
                    guard type == .import || (type == .setup && !succeeded) else { return }
                    var arrival: CloudArrival = []
                    if self.restoration.holdsProfileWrites { arrival.formUnion([.reload, .downloadFinished]) }
                    if type == .import { arrival.insert(.imported) }
                    self.receiveCloudData(arrival)
                }
            }
        ]
    }

    private func scheduleCloudReload() {
        reloadTask?.cancel()
        reloadTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            // .localChange, not .reload: this fires from .NSPersistentStoreRemoteChange, which
            // Core Data posts for the device's OWN local commits (every ordinary habit
            // completion), not only genuine cross-device CloudKit imports — see .localChange's
            // own comment below for why that matters.
            self?.receiveCloudData(.localChange)
        }
    }

    // What arrived from iCloud and what the app does about it (in this order):
    // re-read the store, end the restoring wait, let the provisional note expire.
    struct CloudArrival: OptionSet {
        let rawValue: Int
        static let reload = CloudArrival(rawValue: 1)
        static let downloadFinished = CloudArrival(rawValue: 2)
        static let imported = CloudArrival(rawValue: 4)
        // A local persistent-store change only — scheduleCloudReload()'s own debounced reaction
        // to .NSPersistentStoreRemoteChange, which Core Data posts for this device's OWN commits
        // (every ordinary habit completion saves to the CloudKit-mirrored SwiftData store), not
        // only for genuine cross-device imports. Re-reads habits/completions exactly like
        // .reload, but must never reconcile the synced profile (selectedStarIndex, etc.) from
        // it: doing so unconditionally on every routine completion could briefly reapply a
        // profile value that hadn't finished round-tripping through CloudKit yet, visibly
        // flipping Home's constellation card to a different/blank one mid-session (2027-01-02
        // fix, traced from a physical-device recording). Genuine profile reconciliation still
        // happens via .reload (checkForNewDay — app foreground/new day) and the dedicated
        // restoration/sign-in paths (settleRestoration, openPersonalStore), all unchanged.
        static let localChange = CloudArrival(rawValue: 8)
    }

    // Every way iCloud data reaches the app goes through here.
    func receiveCloudData(_ arrival: CloudArrival) {
        #if DEBUG
        if restoreDelay.hold(arrival) { return }
        #endif
        applyCloudData(arrival)
    }

    private func applyCloudData(_ arrival: CloudArrival) {
        if arrival.contains(.reload) { reloadFromStore() }
        if arrival.contains(.localChange) { reloadFromStore(reconcilingProfile: false) }
        if arrival.contains(.downloadFinished), restoration.holdsProfileWrites { settleRestoration(.downloadFinished) }
        // Re-read first (an arrived profile is reconciled), then the note may go.
        if arrival.contains(.imported) { sync?.expireProvisionalIfAlone() }
    }

    #if DEBUG
    // Debug builds only, for the restore device test (T3/T4/T3b): launched with
    // `-WahjDelayRestore <seconds>`, the app leaves what iCloud has delivered unread for that
    // long after the account's storage opens, then handles it once. The download isn't touched:
    // Core Data keeps storing the records as usual; only the app's reading of them waits.
    @ObservationIgnored var restoreDelay = RestoreDelay(seconds: UserDefaults.standard.double(forKey: "WahjDelayRestore"))
    @ObservationIgnored private var restoreDelayTask: Task<Void, Never>?

    private func startRestoreDelay() {
        guard let until = restoreDelay.start() else { return }
        restoreDelayTask?.cancel()
        restoreDelayTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, until.timeIntervalSinceNow)))
            guard !Task.isCancelled else { return }
            self?.releaseRestoreDelay()
        }
    }

    // The delay is over: what arrived meanwhile is handled now, once.
    func releaseRestoreDelay(now: Date = .now) {
        guard let held = restoreDelay.release(now: now) else { return }
        applyCloudData(held)
    }
    #endif

    private func scheduleProfileSave() {
        profileTask?.cancel()
        profileTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, let self, self.canPersist else { return }
            // Held while a returning user's profile may still be arriving (saved once it's in).
            guard !self.restoration.holdsProfileWrites else { return }
            self.sync?.saveProfile(from: self.defaults)
        }
    }

    // Reads the merged data from the store (each completion counts once) and recomputes
    // points, stars and streaks from it.
    // `reconcilingProfile`: false for a routine local-change reload (.localChange above) — see
    // that case's own comment. Habit/completion reload behavior below is identical either way;
    // only the profile-reconciliation step (and the restoration check tied to it) is skipped.
    func reloadFromStore(reconcilingProfile: Bool = true) {
        guard canPersist, let store = sync else { return }
        store.refresh()
        let loaded = store.load(keepingLocalFieldsFrom: habits)
        let demo = habits.filter(\.isDemoData)
        if loaded.log != log { log = loaded.log }
        let merged = loaded.habits + demo
        if merged != habits { habits = merged }
        if reconcilingProfile {
            store.applyProfile(to: defaults)
            // The account's profile has arrived from iCloud: restoring is done.
            if restoration.holdsProfileWrites, store.hasSyncedProfile { settleRestoration(.profileArrived) }
        }
        // Taps from several devices reached today's goal together: today counts as done (once).
        for index in habits.indices
        where habits[index].todayCount > 0 && habits[index].isDoneToday && !isCompleted(habits[index], on: .now) {
            addCompletion(at: index)
        }
        recompute()
    }

    // Loads the data of the account that just signed in (or clears it on sign-out).
    func activate(account newAccountID: String?, prefetch: PersonalStore.PersonalStorePrefetch? = nil) {
        guard newAccountID != accountID else { return }

        // Reminders belong to the previous account; don't show its habit names to the next one.
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
        sync = nil
        restoration.reset()
        restorationTimeout?.cancel(); restorationTimeout = nil
        isRestoringAccount = false
        personalSyncIssue = nil
        canPersist = false
        accountID = newAccountID
        habits = []
        log = HabitLog()
        missedSummary = nil
        isStreakCardRequested = false
        justFinished = nil
        skippedMissedIDs = []

        guard let newAccountID else {
            // Signed out: nothing of the previous account stays in memory.
            // Its saved data stays in its own defaults for the next sign-in.
            defaults = .standard
            recompute()
            return
        }
        defaults = Self.accountDefaults(for: newAccountID)
        habits = loadHabits()
        log = loadLog()
        openPersonalStore(for: newAccountID, prefetch: prefetch)
        canPersist = true
        checkForNewDay()
    }

    // Cold-launch entry point (2026-12-29): same end result as `activate(owner:adoptingFrom:)`,
    // but for the common case — an ordinary relaunch of an account whose SwiftData store is
    // already set up, nothing to adopt from a previous account — the data that actually scales
    // with how much history the account has (habits, completions, today's taps, forgiven days)
    // is read on a background actor first, so that run of SwiftData fetches doesn't block the
    // main actor during the launch intro's melt/dissolve window. Falls back to the ordinary,
    // fully-synchronous `activate(owner:adoptingFrom:)` for everything else — adopting a previous
    // account, no container, or not yet migrated — so first-ever sign-in and every less-common
    // path behave exactly as before; only an already-migrated account's OWN relaunch changes.
    @MainActor
    func activateColdLaunch(owner: String, adoptingFrom previous: String?) async {
        guard previous == nil else {
            activate(owner: owner, adoptingFrom: previous)
            return
        }
        // `PersonalStore.container` is a lazy, exactly-once static: if WahjApp's prewarm task
        // hasn't finished building it yet, touching it directly here (on the main actor) would
        // still block the main actor on that same first-touch CloudKit setup cost — the exact
        // stall this whole cold-launch path exists to avoid. Touching it from a detached task
        // first means whichever thread (this one or prewarm's) actually pays that cost, it's
        // never the main actor, so the launch intro's TimelineView keeps rendering frames.
        guard let container = await Task.detached(priority: .userInitiated, operation: {
            PersonalStore.container
        }).value, PersonalStore(owner: owner, container: container).isMigrated else {
            activate(owner: owner, adoptingFrom: previous)
            return
        }
        let today = DayKey.key(for: .now)
        let reader = PersonalStore.BackgroundReader(modelContainer: container)
        let prefetch = await reader.prefetch(owner: owner, today: today)
        activate(account: owner, prefetch: prefetch)
    }

    // Adds habits from data saved on this device before accounts were separated.
    // Only called after the user agrees (see LegacyHabitMigration).
    func importLegacyHabits(_ legacy: [Habit]) {
        guard canPersist else { return }
        let existing = Set(habits.map(\.id))
        let new = legacy.filter { !existing.contains($0.id) }.map { old -> Habit in
            var habit = old
            // Their earlier progress has no log entries: keep it as the journey's baseline
            // (shown on the habit card), without inventing points or streak days.
            habit.baselineCompletedDays = old.completedDays
            habit.todayCount = 0
            return habit
        }
        habits.append(contentsOf: new)
        recompute()
    }

    // MARK: - Shared journeys

    private func notifyShared(at index: Int, done: Bool) {
        guard habits.indices.contains(index), habits[index].sharedJourneyID != nil else { return }
        completionObserver?(habits[index], DayKey.key(for: .now), done)
    }

    func habit(forJourney journeyID: String) -> Habit? {
        habits.first { $0.sharedJourneyID == journeyID }
    }

    // Links (or unlinks) one of the user's habits to a friends journey. Only
    // completions made after linking are shared; the personal log is unchanged.
    func linkHabit(_ id: UUID, toJourney journeyID: String?) {
        guard let index = habits.firstIndex(where: { $0.id == id }) else { return }
        habits[index].sharedJourneyID = journeyID
    }

    // After accepting an invite: the shared habit joins the user's own habits.
    func addSharedHabit(title: String, icon: String, days: Set<Int>, journeyID: String) {
        guard canPersist, habit(forJourney: journeyID) == nil else { return }
        var habit = Habit(
            name: title, icon: icon, days: days.isEmpty ? Set(0...6) : days,
            reminderEnabled: false, reminderTime: .now, durationDays: 21, dailyGoal: 1
        )
        habit.sharedJourneyID = journeyID
        habits.append(habit)
        recompute()
    }

    // MARK: - Reading progress

    func isCompleted(_ habit: Habit, on date: Date) -> Bool {
        let key = DayKey.key(for: date)
        return log.records.contains { $0.habitID == habit.id && $0.day == key }
    }

    // Whether the habit is due that day (its weekday, after it was created, journey not finished).
    func isDue(_ habit: Habit, on date: Date) -> Bool {
        timeline(for: habit).isDue(date, key: DayKey.key(for: date))
    }

    // Which habits (by id, every habit including demo ones — callers filter those out themselves,
    // same as isDue above) are due on each of the given dates. One Timeline per habit, built once
    // and reused across every date, instead of asking isDue to rebuild one per (date, habit) pair.
    // 2026-12-30: Home's day strip (Lujain/lujainbgview.swift's `days`) was the dominant source of
    // this — up to ~30 days x every habit, read twice per draw.
    func dueHabitIDs(for dates: [Date]) -> [Date: Set<UUID>] {
        let calendar = DayKey.calendar()
        let timelines = habits.map { (id: $0.id, line: timeline(for: $0)) }
        return Dictionary(uniqueKeysWithValues: dates.map { date in
            let key = DayKey.key(for: date, calendar: calendar)
            let due = Set(timelines.filter { $0.line.isDue(date, key: key) }.map(\.id))
            return (date, due)
        })
    }

    // Only today's completions can be changed for now; past days are read-only
    // and future days can't be completed.
    func canEditCompletion(on date: Date) -> Bool {
        Calendar.current.isDate(date, inSameDayAs: .now)
    }

    func constellationPoints(_ index: Int) -> Int {
        constellations.points.indices.contains(index) ? constellations.points[index] : 0
    }

    func isConstellationUnlocked(_ index: Int) -> Bool {
        constellations.isUnlocked(index)
    }

    private func timeline(for habit: Habit) -> HabitProgress.Timeline {
        HabitProgress.Timeline(habit: habit, log: log, includeDemo: includeDemo, calendar: DayKey.calendar())
    }

    // Everything derived from the log: journey days, streaks, points, unlocked constellations.
    // Returns the Timeline built for each habit (keyed by id) along the way, so a caller that needs
    // to look at missed days right after (checkForNewDay/continueAfterMiss/restoreStreak, each
    // immediately followed by showNextMissed()) can reuse them instead of HabitProgress re-scanning
    // the whole completion log per habit a second and third time for data that hasn't changed since.
    // Every other caller of recompute() just ignores the return value, unchanged.
    @discardableResult
    private func recompute() -> [UUID: HabitProgress.Timeline] {
        let calendar = DayKey.calendar()
        today = Calendar.current.startOfDay(for: .now)

        // Built once from the current habits/log, before any mutation below — the fields a Timeline
        // actually reads (id, days, createdAt, durationDays, journeyStartDate, baselineCompletedDays,
        // isDemoData) are never touched by this function's own mutations (completedDays, streakCount,
        // lastCompletedDate only), so this is exactly the same Timeline each consumer below would
        // have built independently.
        let timelines = Dictionary(habits.map { ($0.id, timeline(for: $0)) }, uniquingKeysWith: { a, _ in a })

        var updated = habits
        for index in updated.indices {
            guard let line = timelines[updated[index].id] else { continue }
            updated[index].completedDays = min(line.journeyCompletions(), updated[index].durationDays)
            updated[index].streakCount = HabitProgress.streak(timelines: [line], today: .now, calendar: calendar)
            if let lastKey = line.completedKeys.last,
               let lastRecord = log.records.last(where: { $0.habitID == updated[index].id && $0.day == lastKey }) {
                updated[index].lastCompletedDate = lastRecord.recordedAt
            } else if updated[index].baselineCompletedDays == nil {
                updated[index].lastCompletedDate = nil
            }
        }
        if updated != habits { habits = updated }

        // Progressive points (2026-12-29): a habit with dailyGoal > 1 that isn't done yet today
        // still earns toward its 5, same star-routing rules as a finished day — never a shared
        // habit's own personal points (those belong only to the journey's shared star), never
        // demo data, and never a habit that's already finished today (that's the flat-5 record
        // path above; counting both would double-award the same day).
        let inProgress = habits.compactMap { habit -> HabitProgress.ProgressiveBonus? in
            guard includeDemo || !habit.isDemoData, habit.sharedJourneyID == nil, !habit.isDoneToday,
                  habit.todayCount > 0 else { return nil }
            let bonus = HabitProgress.progressiveBonus(todayCount: habit.todayCount, dailyGoal: habit.dailyGoal)
            guard bonus > 0 else { return nil }
            let selected = defaults.object(forKey: "selectedStarIndex") as? Int
            let index = Self.completionConstellation(selected: selected, habitConstellation: habit.constellationIndex)
            return HabitProgress.ProgressiveBonus(constellationIndex: index, points: bonus)
        }
        constellations = HabitProgress.constellations(from: log.records, includeDemo: includeDemo, inProgress: inProgress)
        // Same habits appStreak/bestAppStreak would themselves re-filter from scratch, but reusing
        // the Timelines already built above instead of asking HabitProgress to build its own second
        // (appStreak) and third (bestAppStreak) independent set from the log.
        let streakTimelines = habits.filter { includeDemo || !$0.isDemoData }.compactMap { timelines[$0.id] }
        appStreak = HabitProgress.appStreak(timelines: streakTimelines, today: .now, calendar: calendar)
        bestAppStreak = max(appStreak, HabitProgress.bestAppStreak(timelines: streakTimelines, today: .now, calendar: calendar))
        refreshNotifications()
        writeWidgetSnapshot(timelines: timelines)
        writeLaunchIntroSnapshot()
        return timelines
    }

    // The launch intro's only data source (Lamis/LaunchIntro.swift): a tiny snapshot of which
    // constellation and how many points, saved whenever progress actually changes, the same
    // guard and index calculation as the widget's own snapshot just above. Never written for
    // demo/preview data or before a real account's habits are loaded; cleared on sign-out
    // (activate(account: nil)) so a signed-out launch never shows a previous account's stars.
    private func writeLaunchIntroSnapshot() {
        guard canPersist, !includeDemo, let accountID, defaults.bool(forKey: "hasCompletedOnboarding") else {
            if !canPersist { LaunchIntroSnapshot.clear() }
            return
        }
        let index = min(max(defaults.integer(forKey: "selectedStarIndex"), 0), HabitProgress.constellationCount - 1)
        LaunchIntroSnapshot(owner: accountID, constellationIndex: index, points: constellationPoints(index),
                           hasHabits: Self.hasRealHabits(in: habits)).save()
    }

    // Same rule Home itself uses (Lujain/lujainbgview.swift's `hasRealHabits`) — whether the card
    // exists at all is about habits existing, never about points (2026-12-30 evaluation: a habit
    // with 0 points still gets Home's card and capsule). Not `private` so
    // WahjTests/LaunchIntroTests.swift can verify this exact rule directly, without needing a
    // full HabitStore/PersonalStore pipeline just to exercise one boolean formula.
    static func hasRealHabits(in habits: [Habit]) -> Bool {
        !habits.filter { !$0.isDemoData }.isEmpty
    }

    // The one WahjWidget prototype's only data source (Shared/WidgetSnapshot.swift): a small,
    // coarse snapshot in the App Group container, refreshed whenever progress actually changes.
    // Same guard as notifications — never for demo/preview data, never before a real account's
    // habits are loaded.
    // `timelines`: see recompute()'s own return value above — when this is called right after it,
    // weekCompletionRatios() below reuses those instead of HabitProgress re-scanning the log once
    // per (day, habit) pair. Missing entries (the default, empty dictionary) fall back to building
    // fresh, exactly as before.
    private func writeWidgetSnapshot(timelines: [UUID: HabitProgress.Timeline] = [:]) {
        guard canPersist, !includeDemo else {
            // Sign-out: never leave the previous account's progress sitting in the widget.
            if !canPersist {
                WahjWidgetSnapshot.clear()
                // Both widget kinds read the same snapshot file (WahjWidget.swift, WahjStreakWidget.swift).
                Task { @MainActor in WidgetCenter.shared.reloadAllTimelines() }
            }
            return
        }
        let index = min(max(defaults.integer(forKey: "selectedStarIndex"), 0), HabitProgress.constellationCount - 1)
        let due = habits.filter { $0.isScheduledToday && !$0.isFinished }
        let todayWeekday = Calendar.current.component(.weekday, from: .now)  // 1 = Sunday
        WahjWidgetSnapshot(
            hasHabits: !habits.isEmpty,
            habitsDueToday: due.count,
            habitsDoneToday: due.filter(\.isDoneToday).count,
            streak: appStreak,
            constellationName: StarProgress.names[index],
            constellationIndex: index,
            constellationPoints: constellationPoints(index),
            weekRatios: weekCompletionRatios(timelines: timelines),
            weekDayStates: weekDayStates(timelines: timelines),
            todayWeekdayIndex: todayWeekday - 1,
            saverAvailable: canUseSaver,
            isArabic: appUsesArabic,
            isMale: UserGender.current.map { $0 == .male },
            generatedAt: .now
        ).save()
        // The snapshot file above is written synchronously (cheap, and must be current before any
        // reload); telling WidgetKit to actually reload is a system IPC call with its own
        // uncontrolled latency, deferred a tick so a habit-completion tap never waits on it.
        // reloadAllTimelines() (not reloadTimelines(ofKind:)): both WahjWidget.swift's Today widget
        // and WahjStreakWidget.swift's Streak widget (including Najima's live today-progress
        // expression) read this same snapshot and both need to redraw, not just the first one
        // (2027-01-01 fix — only "WahjWidget" was being told to reload; the Streak widget kind,
        // "WahjStreakWidget", was only ever refreshed by iOS's own background budget, not on taps).
        Task { @MainActor in
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    // The last 7 days (oldest first, today last), each the fraction of that day's due habits that
    // were completed — nil when nothing was due that day, so a rest day never reads as "missed".
    // Same due/finished rules as `writeWidgetSnapshot`'s own today-only filter, just per past day.
    // 2026-12-30: one Timeline per habit, reused across all 7 days (from `timelines` when supplied,
    // else built fresh here) instead of `isDue` rebuilding one per (day, habit) pair — this ran
    // twice per launch (reloadFromStore()'s recompute() and checkForNewDay()'s own), 7x88 each time.
    private func weekCompletionRatios(timelines: [UUID: HabitProgress.Timeline] = [:]) -> [Double?] {
        let calendar = Calendar.current
        return (0..<7).reversed().map { offset -> Double? in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: .now) else { return nil }
            let key = DayKey.key(for: day)
            let due = habits.filter { (timelines[$0.id] ?? timeline(for: $0)).isDue(day, key: key) && !$0.isFinished }
            guard !due.isEmpty else { return nil }
            let done = due.filter { isCompleted($0, on: day) }.count
            return Double(done) / Double(due.count)
        }
    }

    // The Streak widget's own week (Dec 28 handoff, section 5): Sunday through Saturday, always —
    // a different convention from the rest of the app's Saturday-first week (Home's day strip,
    // `DayKey.weekdayIndex`). A richer per-day state than `weekCompletionRatios` above, which only
    // tells "what fraction of that day got done" and can't tell a missed day from one the monthly
    // saver forgave, or a future day from a plain rest day.
    private func weekDayStates(timelines: [UUID: HabitProgress.Timeline] = [:]) -> [WidgetDayState] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let todayWeekday = calendar.component(.weekday, from: today)  // 1 = Sunday ... 7 = Saturday
        guard let sunday = calendar.date(byAdding: .day, value: -(todayWeekday - 1), to: today) else {
            return Array(repeating: .rest, count: 7)
        }
        return (0..<7).map { offset -> WidgetDayState in
            guard let day = calendar.date(byAdding: .day, value: offset, to: sunday) else { return .rest }
            let key = DayKey.key(for: day)
            let due = habits.filter { (timelines[$0.id] ?? timeline(for: $0)).isDue(day, key: key) && !$0.isFinished }
            guard !due.isEmpty else { return .rest }
            if day > today { return .future }

            let isToday = calendar.isDate(day, inSameDayAs: today)
            let doneCount = due.filter { isCompleted($0, on: day) }.count
            if isToday { return doneCount >= due.count ? .todayDone : .todayOpen }

            if doneCount >= due.count { return .done }
            let forgiven = due.filter { (timelines[$0.id] ?? timeline(for: $0)).isForgiven(key) }
            if !forgiven.isEmpty && doneCount + forgiven.count >= due.count { return .saved }
            return doneCount > 0 ? .partlyDone : .missed
        }
    }

    // MARK: - Notifications

    @ObservationIgnored private var notificationTask: Task<Void, Never>?

    // Rebuilds Nujaima's notifications from the current progress (see NujaimaNotifications.swift).
    // Debounced, so several changes in a row schedule once. One rebuild at a time: a newer
    // one waits for a rebuild that is already adding requests (so an older plan can't land
    // after a newer one), and iOS is asked for time to finish if the app is left meanwhile.
    func refreshNotifications() {
        guard canPersist, !includeDemo else { return }
        let previous = notificationTask
        previous?.cancel()
        notificationTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            await previous?.value
            guard let self, !Task.isCancelled, self.canPersist else { return }
            let background = UIApplication.shared.beginBackgroundTask(withName: "wahj.reminders")
            await NujaimaNotifications.reschedule(NotificationPlanner.plan(self.notificationSnapshot()))
            UIApplication.shared.endBackgroundTask(background)
        }
    }

    private func notificationSnapshot() -> NotificationPlanner.Snapshot {
        let index = min(max(defaults.integer(forKey: "selectedStarIndex"), 0), HabitProgress.constellationCount - 1)
        return NotificationPlanner.Snapshot(
            habits: habits,
            isDue: { [unowned self] habit, day in self.isDue(habit, on: day) },
            isCompletedToday: { [unowned self] habit in self.isCompleted(habit, on: .now) },
            streak: appStreak,
            constellationName: StarProgress.names[index],
            constellationPoints: constellationPoints(index),
            name: displayName
        )
    }

    // MARK: - Completion log

    // Adds today's completion once; pressing again or relaunching never adds a second one.
    private func addCompletion(at index: Int) {
        let habit = habits[index]
        let key = DayKey.key(for: .now)
        guard !log.records.contains(where: { $0.habitID == habit.id && $0.day == key }) else { return }

        let selected = defaults.object(forKey: "selectedStarIndex") as? Int
        let constellation = Self.completionConstellation(selected: selected, habitConstellation: habit.constellationIndex)
        log.records.append(CompletionRecord(
            habitID: habit.id, day: key, constellationIndex: constellation,
            recordedAt: .now, isDemo: habit.isDemo, isShared: habit.sharedJourneyID != nil
        ))
        saveLog()
    }

    // Where a new completion's points go: the star the person has chosen now. Before
    // 2026-12-13 this was the star chosen when the habit was created, so after choosing a new
    // star (e.g. العقرب) older habits kept feeding the old one, or the first open one once it was
    // full, and the chosen star stopped lighting up. The habit's own star is only a fallback.
    // A full or locked choice still passes its points on (HabitProgress.constellations).
    nonisolated static func completionConstellation(selected: Int?, habitConstellation: Int?) -> Int {
        min(max(selected ?? habitConstellation ?? 0, 0), HabitProgress.constellationCount - 1)
    }

    private func removeCompletion(at index: Int) {
        let id = habits[index].id
        let key = DayKey.key(for: .now)
        log.records.removeAll { $0.habitID == id && $0.day == key }
        sync?.deleteCompletion(habitID: id, day: key)   // saving alone never deletes (see PersonalStore)
        saveLog()
    }

    // MARK: - Adding, editing, deleting

    func add(_ habit: Habit) {
        habits.append(habit)
        recompute()   // also refreshes Nujaima's notifications
    }

    // Saves edited settings and keeps today's progress consistent with them.
    func update(_ habit: Habit) {
        resetCountsIfNewDay()
        guard let index = habits.firstIndex(where: { $0.id == habit.id }) else { return }
        let old = habits[index]

        // Adding days shouldn't turn past days into "missed" ones.
        // Only forgive the past if nothing was actually missed before the edit.
        let hadMissed = hasMissedDay(old)

        var updated = habit
        // Progress always comes from the stored habit, not the edit-screen copy.
        updated.todayCount = min(old.todayCount, habit.dailyGoal)
        updated.completedDays = min(old.completedDays, habit.durationDays)
        updated.lastLogDate = old.lastLogDate
        updated.lastCompletedDate = old.lastCompletedDate
        updated.previousCompletedDate = old.previousCompletedDate
        updated.lastResolvedDate = old.lastResolvedDate
        updated.streakCount = old.streakCount
        updated.favorite = old.favorite
        updated.journeyStartDate = old.journeyStartDate
        updated.baselineCompletedDays = old.baselineCompletedDays
        updated.isDemo = old.isDemo
        updated.sharedJourneyID = old.sharedJourneyID
        updated.createdAt = old.createdAt
        if habit.days != old.days && !hadMissed {
            updated.lastResolvedDate = Calendar.current.date(byAdding: .day, value: -1, to: .now)
        }
        habits[index] = updated

        // A new daily goal can change whether today counts as done.
        let wasDone = old.isDoneToday && old.todayCount > 0
        let isDone = habits[index].isDoneToday && habits[index].todayCount > 0
        if wasDone && !isDone {
            removeCompletion(at: index)
        } else if !wasDone && isDone {
            habits[index].lastLogDate = .now
            addCompletion(at: index)
        }
        recompute()
        if wasDone != isDone { notifyShared(at: index, done: isDone) }

        // A shorter duration can finish the journey right away.
        if habits[index].isFinished && !old.isFinished {
            justFinished = habits[index]
        }

    }

    // The star on the left of each card.
    func toggleFavorite(_ habit: Habit) {
        guard let index = habits.firstIndex(where: { $0.id == habit.id }) else { return }
        habits[index].favorite = !habits[index].isFavorite
    }

    // Its log entries stay, so points already earned aren't taken away.
    func delete(_ habit: Habit) {
        habits.removeAll { $0.id == habit.id }
        sync?.deleteHabit(id: habit.id)   // saving alone never deletes (see PersonalStore)
        // A shared habit's own journey membership lives in CloudKit, not here: leave it too,
        // or the person stays an active member forever and keeps being cheered.
        if habit.sharedJourneyID != nil { sharedHabitDeletionObserver?(habit) }
        recompute()
    }

    // MARK: - Logging

    // Logs one more time for today (e.g. "I drank a glass of water"); the shared entry point
    // behind both the + button and `toggleDone`'s own tap.
    func logOnce(_ habit: Habit) {
        resetCountsIfNewDay()
        guard let index = habits.firstIndex(where: { $0.id == habit.id }),
              habits[index].canLogToday else { return }

        habits[index].todayCount += 1
        habits[index].lastLogDate = .now
        // Each tap is its own event (unique ID), so it's counted once on every device.
        sync?.recordTap(habitID: habits[index].id, amount: 1)
        if habits[index].isDoneToday {
            completeToday(at: index)
        } else {
            // Not finished yet: completeToday's own recompute() doesn't run, but a tap toward a
            // dailyGoal > 1 habit can still move its progressive bonus (HabitProgress.
            // progressiveBonus), which only recompute() refreshes.
            recompute()
        }
    }

    // Undoes the last tap, whether it came from the + button or `toggleDone`.
    func undoOnce(_ habit: Habit) {
        guard let index = habits.firstIndex(where: { $0.id == habit.id }),
              habits[index].todayCount > 0 else { return }

        let wasDone = habits[index].isDoneToday
        if wasDone {
            uncompleteToday(at: index)
        }
        habits[index].todayCount -= 1
        sync?.undoTaps(habitID: habits[index].id, all: false)
        // uncompleteToday's own recompute() ran above with the still-old todayCount (correct: it
        // only needed to see the completion record disappear); this one picks up the progressive
        // bonus at the new, lower todayCount. Harmless to also run it for the wasDone case —
        // recompute() is idempotent — but only strictly needed when uncompleteToday didn't run.
        recompute()
    }

    // The main tap target (the ring/checkbox wherever a habit is shown): one real completion
    // per tap, same as `logOnce`, so a habit set to several times a day genuinely needs that many
    // taps; tapping again once it's done undoes the most recent one, via `undoOnce`. For a
    // once-a-day habit (dailyGoal 1, the common case) this is exactly the old one-tap-done,
    // one-tap-undo behavior, because one tap always equals the whole goal.
    func toggleDone(_ habit: Habit) {
        guard let current = habits.first(where: { $0.id == habit.id }) else { return }
        // One tap, one save: logOnce/undoOnce (and completeToday/uncompleteToday within them)
        // each touch `habits` more than once — batched so the checkbox animation isn't waiting
        // on several redundant SwiftData commits in a row for what is still a single user action.
        // persisting: false — see batchingSaves's own comment: none of this ever needs the
        // habits-array save at all; the completion log save (saveLog(), inside logOnce/undoOnce)
        // is the one write a completion tap actually needs.
        batchingSaves(persisting: false) {
            if current.isDoneToday {
                undoOnce(current)
            } else {
                logOnce(current)
            }
        }
    }

    private func completeToday(at index: Int) {
        let wasFinished = habits[index].isFinished
        addCompletion(at: index)
        recompute()
        notifyShared(at: index, done: true)

        if habits[index].isFinished && !wasFinished {
            justFinished = habits[index]
        }
    }

    private func uncompleteToday(at index: Int) {
        removeCompletion(at: index)
        recompute()
        notifyShared(at: index, done: false)

    }

    // MARK: - New day & missed days

    // Called when the app opens, comes back to the front, or passes midnight:
    // resets today's counters and asks about any missed habit again.
    func checkForNewDay() {
        // iCloud change notifications aren't guaranteed: also re-read the store when
        // the app comes back to the front.
        receiveCloudData(.reload)
        resetCountsIfNewDay()
        let timelines = recompute()
        skippedMissedIDs = []
        showNextMissed(timelines: timelines)
    }

    // Today's counters start from zero each new day.
    private func resetCountsIfNewDay() {
        for index in habits.indices {
            if let last = habits[index].lastLogDate, !Calendar.current.isDateInToday(last),
               habits[index].todayCount != 0 {
                habits[index].todayCount = 0
            }
        }
    }

    // Shows the next missed habit (if any) that the user hasn't closed with X button.
    // While the monthly chance is available, a habit that missed the day it restores
    // (saverDate) comes first, so the page's restore button always helps the habit shown.
    // `timelines`: Timelines a caller already built for the same habits/log (recompute()'s own
    // return value, when this is called right after it — see checkForNewDay/continueAfterMiss/
    // restoreStreak) so the per-habit scans below don't rebuild them a second/third time. Missing
    // entries (the default, empty dictionary) just fall back to building fresh, exactly as before.
    func showNextMissed(timelines: [UUID: HabitProgress.Timeline] = [:]) {
        let waiting = habits.filter { hasMissedDay($0, timelines: timelines) && !skippedMissedIDs.contains($0.id) }
        guard !waiting.isEmpty else {
            if missedSummary != nil { missedSummary = nil }
            return
        }
        // Habits that missed the day the restore brings back come first.
        var ordered = waiting
        if canUseSaver, let day = saverDate {
            ordered = waiting.filter { missedDays(of: $0, timelines: timelines).contains(day) }
                + waiting.filter { !missedDays(of: $0, timelines: timelines).contains(day) }
        }
        let summary = MissedSummary(habits: ordered)
        if missedSummary != summary { missedSummary = summary }
    }

    // X button on the missed page: don't ask about these habits again until the app is opened next time.
    func skipMissed(_ summary: MissedSummary) {
        skippedMissedIDs.formUnion(summary.habits.map(\.id))
    }

    // "Start a new streak" on the missed page: every habit shown starts again.
    func restartMissed(_ summary: MissedSummary) {
        for habit in summary.habits { resolveMissed(habit, resetProgress: true) }
    }

    // A habit is missed if one of its chosen days passed (before today) without being completed.
    // `timelines`: see showNextMissed(timelines:) above — reused when the caller already has one
    // for this habit from a recompute() just before it, built fresh (the original behavior) otherwise.
    private func hasMissedDay(_ habit: Habit, timelines: [UUID: HabitProgress.Timeline] = [:]) -> Bool {
        !missedDays(of: habit, timelines: timelines).isEmpty
    }

    // The habit's chosen days that passed (before today, after it was last handled) without
    // being completed or restored with the monthly saver.
    private func missedDays(of habit: Habit, timelines: [UUID: HabitProgress.Timeline] = [:]) -> [Date] {
        guard !habit.isFinished else { return [] }
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let lastHandled = [habit.createdAt, habit.lastCompletedDate, habit.lastResolvedDate]
            .compactMap { $0 }
            .max() ?? .now

        guard var day = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: lastHandled)) else {
            return []
        }
        let line = timelines[habit.id] ?? timeline(for: habit)
        var missed: [Date] = []
        while day < today {
            let key = DayKey.key(for: day)
            if habit.days.contains(Habit.dayIndex(of: day)), !line.isCompleted(key), !line.isForgiven(key) {
                missed.append(day)
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return missed
    }

    // The calendar day the monthly saver restores: the most recent missed day of any habit.
    var saverDate: Date? {
        habits.flatMap { missedDays(of: $0) }.max()
    }

    // The streak saver's free monthly allowance (Pro raises this later; this store doesn't know
    // about Pro yet, so it's a plain constant here, not read from anywhere else).
    static let monthlySaverLimit = 2

    // This device's own uses this calendar month (never iCloud) — filtered live from the
    // recorded dates, so month rollover needs no active reset.
    private var localSaverUsesThisMonth: Int {
        let uses = (defaults.array(forKey: saverUsesKey) as? [Date]) ?? []
        return uses.filter { Calendar.current.isDate($0, equalTo: .now, toGranularity: .month) }.count
    }

    // The streak saver can be used up to monthlySaverLimit times per calendar month. Checked
    // against the synced count first (every one of the account's devices agrees on that), and
    // against this device's own local count too — the same belt-and-suspenders this always did,
    // now counting instead of just checking "used at all".
    var canUseSaver: Bool {
        if let sync, sync.saverUses(in: .now) >= Self.monthlySaverLimit { return false }
        return localSaverUsesThisMonth < Self.monthlySaverLimit
    }

    // Records one use: today's date, both in the running tally this device checks and in the
    // single "last used" marker older code/tests still read.
    private func recordLocalSaverUse() {
        defaults.set(Date.now, forKey: saverKey)
        var uses = (defaults.array(forKey: saverUsesKey) as? [Date]) ?? []
        uses.append(Date.now)
        defaults.set(uses, forKey: saverUsesKey)
    }

    // "Use this month's chance": keep the progress and forgive the missed day.
    // Restores one missed calendar day (saverDate) for every habit that was due and not done
    // on it, so that day keeps the streak. Other missed days, completions and points are
    // unchanged. A habit whose only miss was that day stops asking; others still ask about
    // their other missed days. Up to monthlySaverLimit times per calendar month.
    func useSaver(_ habit: Habit) {
        guard canUseSaver, let day = saverDate else { return }
        if canPersist { recordLocalSaverUse() }
        sync?.recordSaverUse(limit: Self.monthlySaverLimit)
        restoreDay(day)
        recompute()
    }

    // MARK: Streak card (Lamis, 2026-12-17; Lamis/StreakCard.swift)
    // A small centered card replaces the full-screen missed page: "Continue" or "Restore your
    // streak". It's shown once per miss; after "Continue" the restore stays reachable from the
    // streak on Home (until it's used, or this month's chance is gone).

    // The missed day "Continue" left restorable (account's defaults, "yyyy-MM-dd").
    private let restorableDayKey = "streakCard.restorableDay"

    // Asked from Home's streak: shows the card again.
    var isStreakCardRequested = false

    // How long after the missed day "Continue" keeps it restorable from Home.
    static let restorableDays = 7

    // The day a restore would bring back: today's missed day, else the one "Continue" kept
    // (for at most restorableDays, so an old miss can't stitch a long-gone streak back together).
    var streakRestoreDay: Date? {
        if let day = saverDate { return day }
        // Read back in the device's time zone, like DayKey.key wrote it.
        let parts = defaults.string(forKey: restorableDayKey)?.split(separator: "-").compactMap { Int($0) } ?? []
        guard parts.count == 3,
              let day = DayKey.calendar().date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])),
              let age = DayKey.calendar().dateComponents([.day], from: day, to: .now).day,
              age <= Self.restorableDays else { return nil }
        return day
    }

    // Home's streak opens the card only while a restore can still be used.
    var canRestoreStreak: Bool { canUseSaver && streakRestoreDay != nil }

    // "Continue": every missed habit is handled (no more card for these days) and keeps its
    // progress; the missed day stays restorable from Home while this month's chance is unused.
    func continueAfterMiss() {
        if let day = saverDate, canPersist { defaults.set(DayKey.key(for: day), forKey: restorableDayKey) }
        // Each resolveMissed(...) ends with its own recompute(); only the last one reflects every
        // habit this loop touched, so that's the one worth reusing below.
        var timelines: [UUID: HabitProgress.Timeline] = [:]
        for habit in habits where hasMissedDay(habit) { timelines = resolveMissed(habit, resetProgress: false) }
        isStreakCardRequested = false
        showNextMissed(timelines: timelines)
    }

    // "Restore your streak" (after the person confirms): this month's chance restores the missed
    // day for every habit due on it, as the monthly saver always has; then every missed habit is
    // handled, so the card doesn't come back for older days.
    func restoreStreak() {
        guard canUseSaver, let day = streakRestoreDay else { return }
        if canPersist { recordLocalSaverUse() }
        sync?.recordSaverUse(limit: Self.monthlySaverLimit)
        restoreDay(day)
        defaults.removeObject(forKey: restorableDayKey)
        for habit in habits where hasMissedDay(habit) { resolveMissed(habit, resetProgress: false) }
        isStreakCardRequested = false
        let timelines = recompute()
        showNextMissed(timelines: timelines)
    }

    private func restoreDay(_ day: Date) {
        let key = DayKey.key(for: day)
        for habit in habits {
            let line = timeline(for: habit)
            if line.isDue(day, key: key) && !line.isCompleted(key) && !line.isForgiven(key) {
                log.forgiven.append(ForgivenDay(habitID: habit.id, day: key))
            }
        }
        saveLog()
    }

    // "Start a new streak": progress goes back to zero.
    func restart(_ habit: Habit) {
        resolveMissed(habit, resetProgress: true)
    }

    @discardableResult
    private func resolveMissed(_ habit: Habit, resetProgress: Bool) -> [UUID: HabitProgress.Timeline] {
        guard let index = habits.firstIndex(where: { $0.id == habit.id }) else { return [:] }
        // Mark everything up to yesterday as handled.
        habits[index].lastResolvedDate = Calendar.current.date(byAdding: .day, value: -1, to: .now)
        if resetProgress {
            // The journey starts again today; earlier log entries (and their points) stay.
            habits[index].journeyStartDate = Calendar.current.startOfDay(for: .now)
            habits[index].baselineCompletedDays = 0
        }
        return recompute()
        // The next missed habit (if any) is shown after this page closes; see RootView.
    }

    // MARK: - Saving

    private func save() {
        if let data = try? JSONEncoder().encode(habits) {
            defaults.set(data, forKey: storageKey)   // kept during the transition (rollback)
        }
        sync?.save(habits: habits)
    }

    private func saveLog() {
        guard canPersist, let data = try? JSONEncoder().encode(log) else { return }
        defaults.set(data, forKey: logKey)   // kept during the transition (rollback)
        sync?.save(log: log)
    }

    private func loadHabits() -> [Habit] {
        guard let data = defaults.data(forKey: storageKey),
              var saved = try? JSONDecoder().decode([Habit].self, from: data) else { return [] }
        // Habits saved before missed-day tracking existed start counting from now.
        for index in saved.indices where saved[index].createdAt == nil {
            saved[index].createdAt = .now
        }
        return saved
    }

    private func loadLog() -> HabitLog {
        guard let data = defaults.data(forKey: logKey),
              let saved = try? JSONDecoder().decode(HabitLog.self, from: data) else { return HabitLog() }
        return saved
    }

    static let samples: [Habit] = [
        Habit(name: "قراءة ١٠ صفحات", icon: "book", days: Set(0...6), reminderEnabled: false,
              reminderTime: .now, durationDays: 21, dailyGoal: 1, completedDays: 4,
              favorite: true, streakCount: 4, baselineCompletedDays: 4, isDemo: true),
        Habit(name: "شرب الماء", icon: "waterbottle.fill", days: Set(0...6), reminderEnabled: false,
              reminderTime: .now, durationDays: 14, dailyGoal: 15, completedDays: 5, streakCount: 5,
              baselineCompletedDays: 5, isDemo: true),
        Habit(name: "مشي ٢٠ دقيقة", icon: "figure.walk", days: Set(0...6), reminderEnabled: false,
              reminderTime: .now, durationDays: 7, dailyGoal: 1, todayCount: 1, completedDays: 3,
              lastLogDate: .now, lastCompletedDate: .now, streakCount: 3,
              baselineCompletedDays: 3, isDemo: true)
    ]
}

// By default iOS hides notifications while the app is open.
// This makes reminders show as a banner (with sound) even then.
final class ReminderPresenter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = ReminderPresenter()

    // Isolated to the main actor (Lamis, 2026-12-19): UNUserNotificationCenterDelegate's async
    // requirements are declared nonisolated by Apple, so without this a tap or a foreground
    // presentation decision could run on a background cooperative-pool thread. On a cold launch
    // from a notification tap that raced with UIKit's own main-thread-only scene state-restoration
    // work and aborted the process (confirmed from a symbolicated device crash report: build 18,
    // Wahj-2026-12-18-185951.ips, crashing frame inside this delegate's async thunk while a
    // UIApplication snapshot/state-restoration update was in flight). Swift inserts the actor hop
    // automatically for async protocol requirements, so conformance and delivery are unaffected.

    // What willPresent decides, pulled out so it's testable without a real UNNotification or
    // CloudKit's own (private, undocumented) push payload format.
    static func presentationOptions(isCheersPush: Bool) -> UNNotificationPresentationOptions {
        // Encouragement's general visible push while Wahj is open: Wahj fetches it now and shows
        // the detailed notification (who, which habit) instead, so it isn't shown twice.
        isCheersPush ? [] : [.banner, .sound, .list]
    }

    // What didReceive does, pulled out the same way. Only noted for the general encouragement
    // push, so the detailed one that follows arrives quietly (Lamis/CheerAlert.swift); opening
    // Wahj works as before.
    @MainActor
    static func noteIfCheersPush(_ isCheersPush: Bool) {
        guard isCheersPush else { return }
        JourneyService.cheersPushOpenedAt = .now
    }

    @MainActor
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        Self.presentationOptions(isCheersPush: JourneyService.isCheersPush(notification.request.content.userInfo))
    }

    @MainActor
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        Self.noteIfCheersPush(JourneyService.isCheersPush(response.notification.request.content.userInfo))
    }
}

// True when Wahj is shown in Arabic (its own setting, see AppLanguage); false in English.
var appUsesArabic: Bool {
    AppLanguage.current == .arabic
}

// The locale for dates and times in the app's language.
var appLocale: Locale {
    AppLanguage.current.locale
}

// Formats numbers in the app's language: Arabic digits (١٢٣) in Arabic, 123 in English.
func arabicNumber(_ value: Int) -> String {
    value.formatted(.number.locale(Locale(identifier: appUsesArabic ? "ar@numbers=arab" : "en")))
}
