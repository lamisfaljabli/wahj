//
//  WidgetSnapshot.swift
//  Shared
//
//  The small, read-only slice of habit progress the one WahjWidget prototype shows —
//  deliberately coarse (counts and a constellation name, never a specific habit's name) so a
//  widget visible on the home/lock screen can't expose which habits someone has or how a
//  shared journey is going. Written by HabitStore (`recompute()`) into the App Group container
//  whenever progress actually changes; the widget extension only ever reads it.
//
//  This file is kept byte-identical in two places — here (added to the Wahj app target via its
//  folder reference) and in Wahj/WahjWidget/WidgetSnapshot.swift (the widget extension's own
//  target) — because the widget extension is a separate target that can't see the app target's
//  sources directly. If you change one, change the other the same way.
//

import Foundation

// One day's state in the Streak widget's Sunday-to-Saturday row (Dec 28 handoff, section 5's
// "Day stars" table). `done`/`partlyDone`/`missed` only ever describe a day before today;
// today is always `todayOpen` or `todayDone`, never any of those three, even if only some of
// today's habits are done — see `todayWeekdayIndex` below for which column that is.
enum WidgetDayState: String, Codable, Equatable {
    case done, todayOpen, todayDone, partlyDone, missed, saved, rest, future
}

// Najima's expression for *today* specifically — one rule, shared by all three widget renderings
// (the Today widget's small and medium layouts, and the Streak widget), so they always agree at
// the same moment (2027-01-01, on request — previously each had its own, and the Today widget's
// picked a face from the overall constellation mood instead of today's own habits, which could
// show winking/sleeping even with today's habits still open). The mood follows today's actual
// habit progress, never a constellation's own "complete" state: a finished star with today's
// habits still open still shows whatever today's own ratio calls for, not sleeping.
enum NajimaMood: String {
    case smiling = "starCharacter", winking = "starWink", sleeping = "starSleeping", sad = "sad_star"

    // Smiling by default (start of day, nothing done yet); winking once at least half of today's
    // due habits are done; sleeping once ALL of them are, and only then; sad once it's evening
    // (20:00, matching the app's own existing greeting boundary — DailyGreetingTests) with zero
    // still done, or the day ended without finishing — rather than smiling all the way through a
    // day that's ending with nothing (or not everything) done. A rest day or a day with nothing
    // due today falls back to the same smiling/sad split by time of day, since there's no ratio.
    static func forToday(habitsDueToday: Int, habitsDoneToday: Int, at date: Date = .now) -> NajimaMood {
        if habitsDueToday > 0, habitsDoneToday >= habitsDueToday { return .sleeping }
        let ratio = habitsDueToday > 0 ? Double(habitsDoneToday) / Double(habitsDueToday) : 0
        if ratio >= 0.5 { return .winking }
        let isEvening = Calendar.current.component(.hour, from: date) >= 20
        return isEvening ? .sad : .smiling
    }
}

struct WahjWidgetSnapshot: Codable, Equatable {
    static let appGroupID = "group.com.Lamis-AlJabli.wahj"
    static let defaultsKey = "widgetSnapshot.v1"

    var hasHabits: Bool
    var habitsDueToday: Int
    var habitsDoneToday: Int
    var streak: Int
    var constellationName: String
    var constellationIndex: Int    // which shape ConstellationGeometry.swift should draw
    var constellationPoints: Int   // 0...100, already the real total for the active constellation
    // Last 7 days, oldest first, today last: fraction of that day's due habits completed, or nil
    // when nothing was due that day (a rest day, never shown as "missed").
    var weekRatios: [Double?]
    // The Streak widget's own week, always Sunday...Saturday (7 entries) regardless of the app's
    // Saturday-first week elsewhere (Home's day strip) — the Dec 28 handoff specifically draws
    // Sunday to Saturday for this widget.
    var weekDayStates: [WidgetDayState] = Array(repeating: .rest, count: 7)
    var todayWeekdayIndex: Int = 0      // 0 = Sunday ... 6 = Saturday, index into weekDayStates
    var saverAvailable: Bool = false    // this month's streak saver hasn't been used yet
    var isArabic: Bool
    var isMale: Bool?              // nil: not chosen yet — the widget falls back to neutral wording
    var generatedAt: Date

    static func load() -> WahjWidgetSnapshot? {
        guard let data = UserDefaults(suiteName: appGroupID)?.data(forKey: defaultsKey) else { return nil }
        return try? JSONDecoder().decode(WahjWidgetSnapshot.self, from: data)
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        UserDefaults(suiteName: Self.appGroupID)?.set(data, forKey: Self.defaultsKey)
    }

    // Sign-out (2026-12-29): without this, the widget would keep showing the previous account's
    // last-known progress until somebody else's data happened to overwrite it — a privacy leak on
    // a home/lock screen. HabitStore calls this instead of `save()` once `canPersist` goes false.
    static func clear() {
        UserDefaults(suiteName: appGroupID)?.removeObject(forKey: defaultsKey)
    }
}
