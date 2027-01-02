//
//  WahjWidget.swift
//  WahjWidget
//
//  One prototype widget — a single .systemSmall "little piece of Wahj's universe". Reads only the
//  coarse WahjWidgetSnapshot (Shared/WidgetSnapshot.swift / WidgetSnapshot.swift in this target),
//  written by HabitStore whenever real progress changes — never a specific habit's name, never
//  Friends/journey data. No continuous animation (WidgetKit renders a static snapshot per
//  timeline entry), no invented numbers when nothing is known yet, and no promise of live/instant
//  updates: the timeline uses `.never` and relies entirely on the app calling
//  WidgetCenter.reloadTimelines, itself still subject to iOS's own refresh budget.
//
//  2026-12-25 redesign, third pass: the "sky diorama" (Najayma grounded under the constellation,
//  a mood-tinted background, a week strip at her feet) — explored in WahjWidget/
//  DesignExploration.swift, shipped for a time, now superseded below.
//
//  2026-12-29 redesign: a text-forward layout (handoff reviewed via
//  WahjWidget/Update1WidgetPreviewsReference.swift's 9 mock states, now folded into the real
//  widget and that reference file removed). Najayma and the constellation glyph keep their roles,
//  but the background is now one fixed dark gradient regardless of mood or the device's own
//  light/dark setting (a deliberate, already-approved decision — a home/lock-screen widget next to
//  completely different system wallpapers reads more consistently with one deliberate look than
//  one that half-matches whatever's nearby), and a title/subtitle text block carries the day's
//  state in words rather than leaving it to composition alone. Gold still only ever means an
//  achievement: every lit star/line is real earned progress (constellationPoints is a cumulative
//  total, same as My Sky) and the counter is always real too — nothing here is ever invented when
//  the state isn't actually known.
//

import WidgetKit
import SwiftUI

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: .now, snapshot: Self.placeholderSnapshot)
    }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        completion(SnapshotEntry(date: .now, snapshot: context.isPreview ? Self.placeholderSnapshot : WahjWidgetSnapshot.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        let entry = SnapshotEntry(date: .now, snapshot: WahjWidgetSnapshot.load())
        completion(Timeline(entries: [entry], policy: .never))
    }

    static let placeholderSnapshot = WahjWidgetSnapshot(
        hasHabits: true, habitsDueToday: 3, habitsDoneToday: 1, streak: 4,
        constellationName: "الدب الأصغر", constellationIndex: 0, constellationPoints: 35,
        weekRatios: [nil, 0, 1, 0.5, 1, 0, 0.33], isArabic: true, isMale: nil, generatedAt: .now)
}

struct SnapshotEntry: TimelineEntry {
    let date: Date
    let snapshot: WahjWidgetSnapshot?
}

// The widget's own small state machine — distinct from anything in the main app — covering only
// what the snapshot can actually tell us (no due-date math, no guessing at intent).
//
// `.connecting` and `.empty` are deliberately two different cases even though they look almost
// identical on screen: a nil snapshot (nothing has ever been written to the App Group, whether
// because nobody's signed in yet, somebody just signed out, or the first real snapshot after
// signing in hasn't landed yet) can't be told apart from a genuinely brand-new account further
// than that, so it gets one honest, non-presuming copy pair ("connecting") rather than a guess at
// which of those three it is. A real snapshot that says `hasHabits == false` is unambiguous — a
// signed-in account that hasn't added a habit yet — and gets its own, more specific copy.
//
// 2026-12-31 correction (Dec 28 widget handoff, section 9): the old version only ever checked
// "something done" vs. "nothing done" and reused one line ("تقدمك حلو") for both nothing-done and
// some-done — that's exactly the bug Lamis reported (0/44 showed "تقدمك حلو / باقي لك ٤٤ عادة"
// instead of "يوم جديد / ٤٤ عادة اليوم"). The handoff's own rule (section 9 notes): "nothing done
// = new day, some done = going well, exactly one left = almost there, all done = day done, star
// complete is its own state" — a star can be complete while habits are still open (handoff's
// VoiceOver sample: "star complete... 2 of 4 done"), so it's checked first, independent of today's
// count.
private enum WidgetMood: Equatable {
    case connecting     // no snapshot yet (signed out, not yet signed in, or still arriving)
    case empty          // signed in, zero habits
    case starComplete   // the selected constellation reached 100 points
    case restDay        // habits exist, none due today
    case morning        // due today, nothing done yet
    case someDone        // due today, 2+ left
    case oneLeft          // due today, exactly 1 left
    case dayDone          // due today, all done

    init(_ snapshot: WahjWidgetSnapshot?) {
        guard let snapshot else { self = .connecting; return }
        guard snapshot.hasHabits else { self = .empty; return }
        // 100, not a shared HabitProgress constant: the widget extension target can't import
        // Shared/HabitProgress.swift (same reason ConstellationGeometry.swift's own header gives
        // for duplicating the app's constellation data here instead of importing it).
        if snapshot.constellationPoints >= 100 { self = .starComplete; return }
        guard snapshot.habitsDueToday > 0 else { self = .restDay; return }
        let left = max(0, snapshot.habitsDueToday - snapshot.habitsDoneToday)
        if snapshot.habitsDoneToday <= 0 { self = .morning }
        else if left == 0 { self = .dayDone }
        else if left == 1 { self = .oneLeft }
        else { self = .someDone }
    }
}

struct WahjWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    var entry: Provider.Entry

    private var snapshot: WahjWidgetSnapshot? { entry.snapshot }
    private var isArabic: Bool { snapshot?.isArabic ?? true }
    private var isMale: Bool? { snapshot?.isMale }
    private var mood: WidgetMood { WidgetMood(snapshot) }

    // Mirrors Lamis/UserGender.swift's `byGender(male:female:unset:)` shape — the widget extension
    // target can't import the app target's helper directly (same reason `arabicDigits` is local
    // here too), so this is its own small copy, not a new pattern.
    private func byGender(male: String, female: String, unset: String) -> String {
        switch isMale {
        case true: male
        case false: female
        case nil: unset
        }
    }
    private var constellationIndex: Int { snapshot?.constellationIndex ?? 0 }
    private var constellationLit: Double {
        guard let points = snapshot?.constellationPoints else { return 0 }
        return max(0, min(1, Double(points) / 100))
    }
    // Whether there's a real due/done count worth showing a counter for. Hidden on a rest day
    // (nothing was ever due) and once the star is complete (handoff section 4 states table).
    private var hasCounter: Bool {
        guard let snapshot, snapshot.habitsDueToday > 0 else { return false }
        return mood != .starComplete
    }

    // Najayma's size/glow per state (handoff section 4 states table). Her position never changes
    // here (Lamis, 2026-12-31: "keep her where she is") — only how big and how lit she is.
    private var mascotScale: CGFloat {
        switch mood {
        case .morning, .restDay, .connecting, .empty: 0.92
        case .someDone, .oneLeft: 1.00
        case .dayDone: 1.06
        case .starComplete: 1.12
        }
    }
    private var mascotGlowOpacity: Double {
        switch mood {
        case .morning, .connecting, .empty: 0.30
        case .restDay: 0.18
        case .someDone, .oneLeft: 0.55
        case .dayDone: 0.85
        case .starComplete: 1.00
        }
    }

    // MARK: - Palette — one fixed dark scene regardless of mood or the device's own appearance
    // setting (2026-12-29, already-approved decision: a home/lock-screen widget reads more
    // consistently with one deliberate look than one that half-matches whatever's nearby).
    private let gold = Color(red: 0xFF / 255, green: 0xEB / 255, blue: 0xA6 / 255)
    private let lilac = Color(red: 0xC6 / 255, green: 0xA7 / 255, blue: 0xE6 / 255)
    private let titleColor = Color(red: 0xFF / 255, green: 0xF4 / 255, blue: 0xFD / 255)
    private let secondaryColor = Color(red: 0xE2 / 255, green: 0xD0 / 255, blue: 0xF5 / 255)
    private let dim = Color.white.opacity(0.3)
    private var glyphLitColor: Color { gold }

    // Shared/WidgetSnapshot.swift's `NajimaMood.forToday` — the one rule every widget uses now, so
    // the Today widgets and the Streak widget always agree (2027-01-01).
    private var najimaMood: NajimaMood {
        NajimaMood.forToday(habitsDueToday: snapshot?.habitsDueToday ?? 0,
                             habitsDoneToday: snapshot?.habitsDoneToday ?? 0,
                             at: entry.date)
    }
    private var mascotName: String { najimaMood.rawValue }

    // 2027-01-01 (Lamis): when Najima's sad, "Going well"/"New day" don't match what's on screen.
    // Only `.morning`/`.someDone` can ever pair with sad — `.oneLeft`'s ratio is always >= 0.5, and
    // restDay/empty/connecting/starComplete keep their own titles regardless of today's ratio.
    private var isSadTitle: Bool { najimaMood == .sad && (mood == .morning || mood == .someDone) }
    private var sadTitle: String {
        isArabic ? "لا يهمك، لسى فيه وقت" : "There's still time"
    }
    // Both this and the "all done" title below are long enough to truncate at the other titles'
    // single-line/higher-scale setup (2027-01-02) — every other mood's title stays short enough
    // to never need the extra room.
    private var titleNeedsExtraRoom: Bool { isSadTitle || mood == .dayDone }

    // How many of today's due habits are still left, the same agreement rules as the app's own
    // Home screen (Lamis/DayCountText.swift's `habitsLeftText`, not reachable across the widget
    // extension's target boundary — small and local here for the same reason `arabicDigits` is).
    // Only ever called with n >= 1 now (the all-done line is its own fixed copy, section 9).
    private func remainingText(_ n: Int) -> String {
        guard isArabic else { return n == 1 ? "1 habit left" : "\(n) habits left" }
        switch n {
        case 1: return "باقي لك عادة"
        case 2: return "باقي لك عادتين"
        case 3...10: return "باقي لك \(arabicDigits(n)) عادات"
        default: return "باقي لك \(arabicDigits(n)) عادة"
        }
    }

    // "يوم جديد / ٤ عادات اليوم": today's total due count, worded as "N habits today", not "N
    // left" — a new day's count, same agreement rules as the rest of the app (DayCountText.swift),
    // not reachable across the widget target boundary.
    private func todayCountText(_ n: Int) -> String {
        guard isArabic else { return n == 1 ? "1 habit today" : "\(n) habits today" }
        switch n {
        case ...1: return "عادة واحدة اليوم"
        case 2: return "عادتين اليوم"
        case 3...10: return "\(arabicDigits(n)) عادات اليوم"
        default: return "\(arabicDigits(n)) عادة اليوم"
        }
    }

    // Medium's title/subtitle text block — the one place each mood's own words live. Copy is the
    // Dec 28 handoff's section 9 table, verbatim; do not rephrase.
    private var title: String {
        if isSadTitle { return sadTitle }
        switch mood {
        case .connecting: return isArabic ? "بانتظار الاتصال بحسابك" : "Waiting to connect"
        case .empty: return isArabic ? "ما عندك عادات" : "No habits yet"
        case .restDay: return isArabic ? "اليوم راحة" : "Rest day"
        case .morning: return isArabic ? "يوم جديد" : "New day"
        case .someDone: return isArabic ? "تقدمك حلو" : "Going well"
        case .oneLeft: return isArabic ? "هانت" : "Almost there"
        case .dayDone: return isArabic ? "كفو أنجزت اليوم" : "Well done today"
        case .starComplete: return isArabic ? "خلصت نجمتك" : "Star complete"
        }
    }
    private var subtitle: String? {
        if isSadTitle {
            let left = max(1, (snapshot?.habitsDueToday ?? 0) - (snapshot?.habitsDoneToday ?? 0))
            return remainingText(left)
        }
        switch mood {
        case .connecting: return isArabic
            ? byGender(male: "افتح وهج وبيتحدث", female: "افتحي وهج وبيتحدث", unset: "بيتحدث أول ما ينفتح وهج")
            : "Open Wahj to update"
        case .empty: return isArabic ? "أول عادة تنضاف من وهج" : "Add your first one in Wahj"
        case .restDay: return isArabic ? "نكمل بكرة" : "Back tomorrow"
        case .morning: return todayCountText(snapshot?.habitsDueToday ?? 0)
        case .someDone, .oneLeft:
            let left = max(1, (snapshot?.habitsDueToday ?? 0) - (snapshot?.habitsDoneToday ?? 0))
            return remainingText(left)
        case .dayDone: return isArabic ? "ما باقي شي" : "Nothing left"
        case .starComplete: return snapshot?.constellationName
        }
    }

    var body: some View {
        Group {
            if family == .systemSmall { smallLayout } else { mediumLayout }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.layoutDirection, isArabic ? .rightToLeft : .leftToRight)
        .containerBackground(for: .widget) { WidgetSkyBackground() }
    }

    // MARK: - Today Small: mascot over a dim constellation flourish, a counter and a one-line
    // title (2026-12-31: the title was missing entirely — handoff section 4 calls for "Counter
    // 21pt, title 12pt bold" at this size too, not just the counter).
    // 2027-01-01 (Lamis, final small-widget layout): three clear zones instead of text fitted
    // around a centered constellation — top-right text block, constellation moved to its own
    // column on the left (narrower, so it never reaches the text's corner), Najayma unchanged at
    // the bottom. Counter, title and subtitle are now all the same size; hierarchy is weight only.
    // 2027-01-01 (approved handoff art, wahj-widget-handoff/images/today): exact pixel spec, not
    // alignment-based. `canvasSide` is the reference canvas the handoff's own numbers were measured
    // against; the small widget's real on-device size can differ slightly, but SwiftUI centers a
    // fixed-size canvas inside the system-provided frame, so this still lands the same way.
    private let canvasSide: CGFloat = 158

    // Every number below is "distance from the start edge" — the right edge in Arabic, the left
    // edge in English — exactly like the handoff measured them, then mirrored here by hand rather
    // than relying on SwiftUI's own leading/trailing alignment: `.position()` does not reliably
    // auto-mirror in this codebase (confirmed separately fixing the Streak widget's weekday row),
    // so every placement below computes its own absolute x and is pinned `.leftToRight` to stop
    // the surrounding RTL environment from mirroring it a second time.
    // `width` is the placed element's own width: 0 for something measured by its center (Najayma),
    // its real width for something measured by its own start-side edge (the text block, the
    // constellation frame).
    private func startX(_ distanceFromStart: CGFloat, width: CGFloat = 0) -> CGFloat {
        isArabic ? (canvasSide - distanceFromStart - width / 2) : (distanceFromStart + width / 2)
    }

    private var smallLayout: some View {
        ZStack {
            // Constellation: the real per-constellation progress glyph (not a generic sparkle) —
            // same drawing code as Home/My Sky's own ConstellationDrawing (gold blurred circle +
            // "sparkle" glyph when lit, plain dim dot when not, no crosshair — ConstellationGlyph.swift
            // already mirrors that style, scaled down for the widget, not reinvented here).
            ConstellationGlyph(index: constellationIndex, lit: constellationLit, litColor: glyphLitColor, dimColor: dim)
                .frame(width: 76, height: 50)
                .position(x: startX(72, width: 76), y: 68)
                .environment(\.layoutDirection, .leftToRight)

            // Najayma: center-measured, not edge-measured — 96pt at her own per-mood scale, tilted
            // 8°, the corner may crop her slightly (that's the approved look, not a layout bug).
            Image(mascotName)
                .resizable().scaledToFit()
                .frame(width: 96 * mascotScale, height: 96 * mascotScale)
                .shadow(color: glyphLitColor.opacity(mascotGlowOpacity), radius: 14)
                .rotationEffect(.degrees(isArabic ? -8 : 8))
                .position(x: startX(30), y: 130)
                .environment(\.layoutDirection, .leftToRight)

            // Text: counter and title share one row now (not stacked), title only — no second
            // line, never reaching Najayma given the 134pt cap (12pt margin holds on both sides:
            // 12 + 134 + 12 = 158, so this block's own screen position is already the same in
            // both languages; still routed through startX so it stays correct if that ever changes).
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                if hasCounter, let snapshot {
                    counterText(snapshot.habitsDoneToday).font(.system(size: 21, weight: .bold)).foregroundStyle(gold)
                        + Text("/\(counterText(snapshot.habitsDueToday))")
                            .font(.system(size: 21, weight: .bold)).foregroundStyle(gold)
                }
                // The sad/all-done titles are longer than any other mood's — scale down first,
                // same as every other mood, then allow a second line only if it still doesn't fit
                // (2027-01-02); every other mood is still the original single, unscaled-by-wrap line.
                Text(title)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(titleColor)
                    .multilineTextAlignment(isArabic ? .trailing : .leading)
                    .lineLimit(titleNeedsExtraRoom ? 2 : 1)
                    .minimumScaleFactor(titleNeedsExtraRoom ? 0.5 : 0.7)
            }
            // The 134pt box itself is placed by startX like everything else above; the content
            // inside it still needs to know which of ITS OWN two sides to hug (a short counter +
            // title shouldn't stretch across the full box) — that's a within-frame content choice,
            // not a re-mirroring of the box's own position, so it's fine to use here.
            .frame(width: 134, alignment: isArabic ? .trailing : .leading)
            .position(x: startX(12, width: 134), y: 23)
            .environment(\.layoutDirection, .leftToRight)
        }
        .frame(width: canvasSide, height: canvasSide)
    }

    // MARK: - Today Medium (Lamis, 2027-01-01, third pass — restoring the original direction):
    // constellation bottom-left, Najayma bottom-right (unchanged), counter/title/subtitle above
    // Najayma, bigger and more deliberately set.
    private var mediumLayout: some View {
        ZStack(alignment: .topLeading) {
            Image(mascotName)
                .resizable().scaledToFit()
                .frame(width: 136 * mascotScale, height: 136 * mascotScale)
                .shadow(color: glyphLitColor.opacity(mascotGlowOpacity), radius: 18)
                .position(x: 48, y: 118)

            // Bottom-left, mirroring Najayma's own bottom-right placement.
            ConstellationGlyph(index: constellationIndex, lit: constellationLit, litColor: glyphLitColor, dimColor: dim)
                .frame(width: 170, height: 70)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(.trailing, 10)
                .padding(.bottom, 16)

            // Above Najayma, on her own side (position unchanged, approved). 2027-01-01 typography
            // pass: counter, title and subtitle now share one consistent size — hierarchy comes
            // from weight (bold counter/title vs. semibold subtitle) and color, not size jumps.
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    // Removed entirely (not just hidden) while nothing's done yet, to leave the
                    // count in the subtitle ("44 habits today") as the only place the number
                    // appears (2027-01-01, Lamis: "the number appears twice") — an invisible
                    // reserved counter still pushed the title in from the subtitle's own start
                    // edge (2027-01-02), so the title now starts flush with the subtitle instead.
                    if hasCounter, let snapshot, snapshot.habitsDoneToday > 0 {
                        counterText(snapshot.habitsDoneToday).font(.system(size: 18, weight: .bold))
                            + Text("/\(counterText(snapshot.habitsDueToday))")
                                .font(.system(size: 18, weight: .semibold)).foregroundStyle(lilac)
                    }
                    // Same rule as the small widget's title: scale down first (to a lower floor for
                    // the longer sad/all-done titles), then allow a second line if it still doesn't
                    // fit — never truncated (2027-01-02).
                    Text(title).font(.system(size: 18, weight: .bold)).foregroundStyle(titleColor)
                        .multilineTextAlignment(.leading)
                        // English stays one line always (2027-01-02: wrapping pushed the subtitle
                        // down into Najayma's head) — Arabic keeps its own existing behavior.
                        .lineLimit(isArabic && titleNeedsExtraRoom ? 2 : 1)
                        .minimumScaleFactor(titleNeedsExtraRoom ? 0.7 : 0.85)
                }
                if let subtitle {
                    Text(subtitle).font(.system(size: 18, weight: .semibold)).foregroundStyle(secondaryColor)
                        .multilineTextAlignment(.leading).lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            .frame(width: 210, alignment: .leading)
            .padding(.leading, 14)
            .padding(.top, 8)
        }
    }

    private func counterText(_ n: Int) -> Text {
        Text(isArabic ? arabicDigits(n) : "\(n)").foregroundStyle(gold)
    }

    // Western digits still read fine in this exact phrase, but the app's own convention is
    // Arabic-Indic digits in Arabic text (Shared/HabitStore.swift's `arabicNumber`, not callable
    // here across the target boundary) — small, local, same mapping, only for 0...9 since nothing
    // this widget shows is ever more than a couple of digits anyway.
    private func arabicDigits(_ n: Int) -> String {
        let map: [Character: Character] = ["0": "٠", "1": "١", "2": "٢", "3": "٣", "4": "٤",
                                           "5": "٥", "6": "٦", "7": "٧", "8": "٨", "9": "٩"]
        return String(n).map { map[$0] ?? $0 }.map(String.init).joined()
    }
}

// The one fixed background every mood and both sizes share (2026-12-29) — see
// WahjWidgetEntryView's own header note on why it no longer varies by mood or color scheme.
// A free function, not a computed property on the entry view, so WidgetMoodRulesTests can assert
// by name that nothing mood-dependent ever reaches into it.
private struct WidgetSkyBackground: View {
    private static func dust(count: Int, size: CGSize, seed: Int) -> [(CGPoint, CGFloat, Double)] {
        (0..<count).map { i in
            let x = CGFloat((i * 71 + seed * 17 + 11) % 331) / 331 * size.width
            let y = CGFloat((i * 53 + seed * 29 + 7) % 211) / 211 * size.height
            let r: CGFloat = i % 5 == 0 ? 1.1 : 0.6
            let o = 0.25 + 0.5 * Double((i * 37 + seed) % 100) / 100
            return (CGPoint(x: x, y: y), r, o)
        }
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                LinearGradient(
                    colors: [Color(red: 0x27 / 255, green: 0x16 / 255, blue: 0x40 / 255),
                             Color(red: 0x47 / 255, green: 0x29 / 255, blue: 0x5F / 255)],
                    startPoint: .topLeading, endPoint: UnitPoint(x: 0.35, y: 1))
                RadialGradient(
                    colors: [Color(red: 0x6E / 255, green: 0x3F / 255, blue: 0x8A / 255).opacity(0.28),
                             Color(red: 0x6E / 255, green: 0x3F / 255, blue: 0x8A / 255).opacity(0)],
                    center: UnitPoint(x: 0.55, y: 0.5), startRadius: 0, endRadius: geo.size.width * 0.55)
                ForEach(Array(Self.dust(count: 26, size: geo.size, seed: 1).enumerated()), id: \.offset) { _, dot in
                    Circle().fill(.white.opacity(dot.2)).frame(width: dot.1 * 2, height: dot.1 * 2)
                        .position(dot.0)
                }
            }
        }
    }
}

// Gallery metadata (the "Add Widget" picker) is declared once on the Widget struct, not per
// snapshot entry, so it can't read the account's own `isArabic` flag — it follows the device's
// own system language instead, the same thing any other un-entry-bound system UI text would do.
func widgetGallerySystemIsArabic() -> Bool {
    Locale.preferredLanguages.first?.hasPrefix("ar") ?? false
}

struct WahjWidget: Widget {
    let kind: String = "WahjWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: Provider()) { entry in
            WahjWidgetEntryView(entry: entry)
        }
        // Dec 28 handoff, section 9, "Gallery: Today" row — exact copy, both languages.
        .configurationDisplayName(widgetGallerySystemIsArabic() ? "اليوم" : "Today")
        .description(widgetGallerySystemIsArabic() ? "عادات اليوم ونقاط نجمتك" : "Today's habits and your star's points")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

// Disposable preview fixtures (task #68): one entry per mood, including the two exact counts
// Lamis reported (0/44 morning, 24/44 someDone, 13/44 someDone — all correct per the state table)
// plus star-complete, which the old fixtures never covered at all.
#Preview(as: .systemSmall) {
    WahjWidget()
} timeline: {
    SnapshotEntry(date: .now, snapshot: WahjWidgetSnapshot( // morning: 0/44
        hasHabits: true, habitsDueToday: 44, habitsDoneToday: 0, streak: 4,
        constellationName: "سهيل", constellationIndex: 6, constellationPoints: 35,
        weekRatios: [nil, 0, 1, 0.5, 1, 0, 0], isArabic: true, isMale: nil, generatedAt: .now))
    SnapshotEntry(date: .now, snapshot: WahjWidgetSnapshot( // someDone: 13/44 (reported correct, unchanged)
        hasHabits: true, habitsDueToday: 44, habitsDoneToday: 13, streak: 4,
        constellationName: "سهيل", constellationIndex: 6, constellationPoints: 45,
        weekRatios: [nil, 0, 1, 0.5, 1, 0, 0.3], isArabic: true, isMale: nil, generatedAt: .now))
    SnapshotEntry(date: .now, snapshot: WahjWidgetSnapshot( // someDone: 24/44 (the screenshot's exact case)
        hasHabits: true, habitsDueToday: 44, habitsDoneToday: 24, streak: 4,
        constellationName: "سهيل", constellationIndex: 6, constellationPoints: 55,
        weekRatios: [nil, 0, 1, 0.5, 1, 0, 0.55], isArabic: true, isMale: nil, generatedAt: .now))
    SnapshotEntry(date: .now, snapshot: WahjWidgetSnapshot( // oneLeft: 2/3
        hasHabits: true, habitsDueToday: 3, habitsDoneToday: 2, streak: 4,
        constellationName: "الدب الأصغر", constellationIndex: 0, constellationPoints: 60,
        weekRatios: [nil, 0, 1, 0.5, 1, 0, 0.67], isArabic: true, isMale: nil, generatedAt: .now))
    SnapshotEntry(date: .now, snapshot: WahjWidgetSnapshot( // dayDone: 3/3, star not complete
        hasHabits: true, habitsDueToday: 3, habitsDoneToday: 3, streak: 5,
        constellationName: "الدب الأصغر", constellationIndex: 0, constellationPoints: 90,
        weekRatios: [nil, 0, 1, 0.5, 1, 0.67, 1], isArabic: true, isMale: false, generatedAt: .now))
    SnapshotEntry(date: .now, snapshot: WahjWidgetSnapshot( // starComplete, habits still open (handoff's own example)
        hasHabits: true, habitsDueToday: 4, habitsDoneToday: 2, streak: 6,
        constellationName: "الدب الأكبر", constellationIndex: 1, constellationPoints: 100,
        weekRatios: [nil, 0, 1, 0.5, 1, 0.67, 1], isArabic: true, isMale: nil, generatedAt: .now))
    SnapshotEntry(date: .now, snapshot: WahjWidgetSnapshot( // restDay
        hasHabits: true, habitsDueToday: 0, habitsDoneToday: 0, streak: 5,
        constellationName: "الدب الأصغر", constellationIndex: 0, constellationPoints: 90,
        weekRatios: [0, 1, 0.5, 1, 0.67, 1, nil], isArabic: true, isMale: nil, generatedAt: .now))
    SnapshotEntry(date: .now, snapshot: WahjWidgetSnapshot( // empty: signed in, no habits
        hasHabits: false, habitsDueToday: 0, habitsDoneToday: 0, streak: 0,
        constellationName: "الدب الأصغر", constellationIndex: 0, constellationPoints: 0,
        weekRatios: [nil, nil, nil, nil, nil, nil, nil], isArabic: true, isMale: nil, generatedAt: .now))
    SnapshotEntry(date: .now, snapshot: nil) // connecting
}

#Preview(as: .systemMedium) {
    WahjWidget()
} timeline: {
    SnapshotEntry(date: .now, snapshot: WahjWidgetSnapshot( // morning: 0/44
        hasHabits: true, habitsDueToday: 44, habitsDoneToday: 0, streak: 4,
        constellationName: "سهيل", constellationIndex: 6, constellationPoints: 35,
        weekRatios: [nil, 0, 1, 0.5, 1, 0, 0], isArabic: true, isMale: nil, generatedAt: .now))
    SnapshotEntry(date: .now, snapshot: WahjWidgetSnapshot( // someDone: 13/44 (reported correct, unchanged)
        hasHabits: true, habitsDueToday: 44, habitsDoneToday: 13, streak: 4,
        constellationName: "سهيل", constellationIndex: 6, constellationPoints: 45,
        weekRatios: [nil, 0, 1, 0.5, 1, 0, 0.3], isArabic: true, isMale: nil, generatedAt: .now))
    SnapshotEntry(date: .now, snapshot: WahjWidgetSnapshot( // someDone: 24/44 (the screenshot's exact case)
        hasHabits: true, habitsDueToday: 44, habitsDoneToday: 24, streak: 4,
        constellationName: "سهيل", constellationIndex: 6, constellationPoints: 55,
        weekRatios: [nil, 0, 1, 0.5, 1, 0, 0.55], isArabic: true, isMale: nil, generatedAt: .now))
    SnapshotEntry(date: .now, snapshot: WahjWidgetSnapshot( // oneLeft: 2/3
        hasHabits: true, habitsDueToday: 3, habitsDoneToday: 2, streak: 4,
        constellationName: "الدب الأصغر", constellationIndex: 0, constellationPoints: 60,
        weekRatios: [nil, 0, 1, 0.5, 1, 0, 0.67], isArabic: true, isMale: nil, generatedAt: .now))
    SnapshotEntry(date: .now, snapshot: WahjWidgetSnapshot( // dayDone: 3/3, star not complete
        hasHabits: true, habitsDueToday: 3, habitsDoneToday: 3, streak: 5,
        constellationName: "الدب الأصغر", constellationIndex: 0, constellationPoints: 90,
        weekRatios: [nil, 0, 1, 0.5, 1, 0.67, 1], isArabic: true, isMale: false, generatedAt: .now))
    SnapshotEntry(date: .now, snapshot: WahjWidgetSnapshot( // starComplete, habits still open (handoff's own example)
        hasHabits: true, habitsDueToday: 4, habitsDoneToday: 2, streak: 6,
        constellationName: "الدب الأكبر", constellationIndex: 1, constellationPoints: 100,
        weekRatios: [nil, 0, 1, 0.5, 1, 0.67, 1], isArabic: true, isMale: nil, generatedAt: .now))
    SnapshotEntry(date: .now, snapshot: WahjWidgetSnapshot( // restDay
        hasHabits: true, habitsDueToday: 0, habitsDoneToday: 0, streak: 5,
        constellationName: "الدب الأصغر", constellationIndex: 0, constellationPoints: 90,
        weekRatios: [0, 1, 0.5, 1, 0.67, 1, nil], isArabic: true, isMale: nil, generatedAt: .now))
    SnapshotEntry(date: .now, snapshot: WahjWidgetSnapshot( // empty: signed in, no habits
        hasHabits: false, habitsDueToday: 0, habitsDoneToday: 0, streak: 0,
        constellationName: "الدب الأصغر", constellationIndex: 0, constellationPoints: 0,
        weekRatios: [nil, nil, nil, nil, nil, nil, nil], isArabic: true, isMale: nil, generatedAt: .now))
    SnapshotEntry(date: .now, snapshot: nil) // connecting
}
