//
//  WahjStreakWidget.swift
//  WahjWidget
//
//  Widget 2: Streak (Dec 28 handoff, section 5) — the current app streak plus the week (Sunday to
//  Saturday) drawn as a constellation: completed days joined by a gold line, a dashed ring marking
//  today, and the monthly streak saver's own ice-blue day/line when it protected one. Reuses the
//  same WahjWidgetSnapshot/Provider as the Today widget (WahjWidget.swift) — one data source
//  (HabitStore.writeWidgetSnapshot's `weekDayStates`/`todayWeekdayIndex`/`saverAvailable`), two
//  widgets.
//
//  2026-12-31 (Lamis): rectangular (medium) only — "the streak widget only for rectangle shape."
//  No small size, and no Najayma ("the design already contains many stars, so adding her makes it
//  feel crowded" was her reasoning for medium specifically; dropping small makes that moot too).
//

import WidgetKit
import SwiftUI

struct StreakWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    var entry: Provider.Entry

    private var snapshot: WahjWidgetSnapshot? { entry.snapshot }
    private var isArabic: Bool { snapshot?.isArabic ?? true }
    private var streak: Int { snapshot?.streak ?? 0 }
    private var dayStates: [WidgetDayState] {
        let states = snapshot?.weekDayStates ?? []
        return states.count == 7 ? states : Array(repeating: .future, count: 7)
    }
    private var todayIndex: Int {
        let index = snapshot?.todayWeekdayIndex ?? 0
        return (0...6).contains(index) ? index : 0
    }
    private var saverAvailable: Bool { snapshot?.saverAvailable ?? false }
    private var habitsDueToday: Int { snapshot?.habitsDueToday ?? 0 }
    private var habitsDoneToday: Int { snapshot?.habitsDoneToday ?? 0 }
    // Shared/WidgetSnapshot.swift's `NajimaMood.forToday` — the one rule every widget uses now,
    // so the Today widgets and this one always agree (2027-01-01). Sad only once there's an
    // existing streak to lose, though — a brand new day ("Starting a new streak", streak reset to
    // 0) stays smiling even at sad time; wink/sleepy are unaffected by streak count.
    private var todayExpression: NajimaMood {
        let raw = NajimaMood.forToday(habitsDueToday: habitsDueToday, habitsDoneToday: habitsDoneToday, at: entry.date)
        return (raw == .sad && streak <= 0) ? .smiling : raw
    }

    private enum StreakMood {
        case open, todayDone, saved, afterMiss, restToday
    }

    private var mood: StreakMood {
        guard streak > 0 else { return .afterMiss }
        if dayStates.contains(.saved) { return .saved }
        switch dayStates[todayIndex] {
        case .rest: return .restToday
        case .todayDone: return .todayDone
        default: return .open
        }
    }

    private var title: String {
        switch mood {
        case .open, .restToday: return isArabic ? "ستريك" : "day streak"
        case .todayDone: return isArabic ? "ستريك" : "day streak"
        case .saved: return isArabic ? "انحفظ الستريك" : "Streak protected"
        case .afterMiss: return isArabic ? "يوم جديد" : "New day"
        }
    }
    private var subtitle: String {
        switch mood {
        case .open: return isArabic ? "باقي عادات اليوم" : "Today still open"
        case .todayDone: return isArabic ? "أنجزت اليوم" : "Today's done"
        case .saved: return isArabic ? "استخدمت فرصة الشهر" : "Used this month's saver"
        case .afterMiss: return isArabic ? "نبدأ ستريك جديد" : "Starting a new streak"
        case .restToday: return isArabic ? "اليوم راحة" : "Rest day"
        }
    }

    // MARK: - Palette (Dec 28 handoff, section 2 + section 5's own glow)
    private let gold = Color(red: 0xFF / 255, green: 0xEB / 255, blue: 0xA6 / 255)
    private let amber = Color(red: 0xF2 / 255, green: 0xB9 / 255, blue: 0x4B / 255)
    private let lilac = Color(red: 0xC6 / 255, green: 0xA7 / 255, blue: 0xE6 / 255)
    private let titleColor = Color(red: 0xFF / 255, green: 0xF4 / 255, blue: 0xFD / 255)
    private let secondaryColor = Color(red: 0xE2 / 255, green: 0xD0 / 255, blue: 0xF5 / 255)
    private let dayLabelColor = Color(red: 0xD9 / 255, green: 0xC4 / 255, blue: 0xF2 / 255)
    private let night = Color(red: 0x33 / 255, green: 0x20 / 255, blue: 0x3F / 255)
    private let iceFill = Color(red: 0xD6 / 255, green: 0xEE / 255, blue: 0xFF / 255)
    private let iceEdge = Color(red: 0x8F / 255, green: 0xCB / 255, blue: 0xFF / 255)
    private let iceGlow = Color(red: 0x7F / 255, green: 0xC4 / 255, blue: 0xFF / 255)

    private static let arabicDayNames = ["أحد", "اثنين", "ثلاثاء", "أربعاء", "خميس", "جمعة", "سبت"]
    private static let englishDayNames = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
    private func dayLabel(_ i: Int) -> String {
        isArabic ? Self.arabicDayNames[i] : Self.englishDayNames[i]
    }

    var body: some View {
        mediumLayout
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .environment(\.layoutDirection, isArabic ? .rightToLeft : .leftToRight)
            .containerBackground(for: .widget) { StreakSkyBackground(saved: mood == .saved) }
            // Handoff section 5: "The 'saved' state also gets an ice-blue inner rim: 1.4 pt
            // #8FCBFF at 0.55, radius 20.8" — traced just inside the widget's own 22pt corner.
            .overlay {
                if mood == .saved {
                    RoundedRectangle(cornerRadius: 20.8, style: .continuous)
                        .stroke(iceEdge.opacity(0.55), lineWidth: 1.4)
                        .padding(1.2)
                }
            }
    }

    // MARK: - Medium (338x158): no Najayma (2026-12-31 correction).
    private var mediumLayout: some View {
        ZStack(alignment: .topLeading) {
            // Both of these already mirror their own x positions by hand for Arabic (`center(_:)`,
            // `dayLabelX(_:)`) — the same device already used for the partlyDone star below. Pinned
            // to .leftToRight so the widget's own RTL environment (set just above, for the title/
            // subtitle text and numberBlock/saverChip ordering) doesn't ALSO auto-mirror these two,
            // which cancelled the manual mirroring out and left the week showing Sunday-to-Saturday
            // left-to-right even in Arabic (2027-01-01 fix).
            StreakRow(dayStates: dayStates, todayIndex: todayIndex, isArabic: isArabic,
                      todayNajimaImageName: todayExpression.rawValue,
                      width: 338, radius: 11.5, sidePadding: 28, baselineY: 112,
                      yOffsets: [0, -3, 1, -4, -1, -3.5, 0],
                      gold: gold, amber: amber, lilac: lilac, night: night,
                      iceFill: iceFill, iceEdge: iceEdge, iceGlow: iceGlow)
                .environment(\.layoutDirection, .leftToRight)

            ZStack {
                ForEach(0..<7, id: \.self) { i in
                    Text(dayLabel(i))
                        .font(.system(size: i == todayIndex ? 11 : 10, weight: .bold))
                        .foregroundStyle(i == todayIndex ? gold : dayLabelColor.opacity(0.75))
                        .position(x: dayLabelX(i), y: 112 + 31)
                }
            }
            .frame(width: 338, height: 158)
            .environment(\.layoutDirection, .leftToRight)

            numberBlock
                .padding(.leading, 18)
                .padding(.top, 12)

            if mood != .saved {
                saverChip
                    .padding(.trailing, 16)
                    .padding(.top, 20)
            }
        }
    }

    // Mirrors StreakRow's own center(_:) formula exactly (medium's width/padding), so the day
    // labels land under the same star they name regardless of language.
    private func dayLabelX(_ i: Int) -> CGFloat {
        let width: CGFloat = 338, sidePadding: CGFloat = 28
        let step = (width - 2 * sidePadding) / 6
        let x = sidePadding + CGFloat(i) * step
        return isArabic ? (width - x) : x
    }

    private var numberBlock: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if streak > 0 {
                Text(isArabic ? arabicDigits(streak) : "\(streak)")
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(gold)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 14, weight: .bold)).foregroundStyle(titleColor)
                    .lineLimit(1).minimumScaleFactor(0.85)
                Text(subtitle).font(.system(size: 11, weight: .bold)).foregroundStyle(secondaryColor)
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .frame(width: 112, alignment: .leading)
            }
        }
    }

    private var saverChip: some View {
        HStack(spacing: 4) {
            // Same streak icon as the rest of the app (Home, My Sky, Friends, Stats) — not the
            // snowflake, which doesn't appear anywhere else as the streak's own symbol (2027-01-01).
            Image(systemName: "flame.fill").font(.system(size: 12, weight: .bold))
            // Dec 28 handoff, section 9 "Saver chip" row — exact copy, both states.
            Text(saverAvailable
                 ? (isArabic ? "فرصة الشهر موجودة" : "Monthly saver ready")
                 : (isArabic ? "استخدمت فرصة الشهر" : "Used this month's saver"))
                .font(.system(size: 10.5, weight: .bold))
        }
        .foregroundStyle((saverAvailable ? iceFill : Color(red: 0xB5 / 255, green: 0xC8 / 255, blue: 0xD8 / 255)).opacity(0.85))
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private func arabicDigits(_ n: Int) -> String {
        let map: [Character: Character] = ["0": "٠", "1": "١", "2": "٢", "3": "٣", "4": "٤",
                                           "5": "٥", "6": "٦", "7": "٧", "8": "٨", "9": "٩"]
        return String(n).map { map[$0] ?? $0 }.map(String.init).joined()
    }
}

// MARK: - The week row: stars, their connecting lines, drawn with absolute geometry (same approach
// as ConstellationGlyph.swift — hand-measured positions, explicitly mirrored by flipping x under
// Arabic rather than relying on automatic RTL layout, since the connecting lines need exact star
// centers to draw between, not just ordered children).
private struct StreakRow: View {
    let dayStates: [WidgetDayState]
    let todayIndex: Int
    let isArabic: Bool
    let todayNajimaImageName: String
    let width: CGFloat
    let radius: CGFloat
    let sidePadding: CGFloat
    let baselineY: CGFloat
    let yOffsets: [CGFloat]
    let gold: Color
    let amber: Color
    let lilac: Color
    let night: Color
    let iceFill: Color
    let iceEdge: Color
    let iceGlow: Color

    private var step: CGFloat { (width - 2 * sidePadding) / 6 }

    private func center(_ i: Int) -> CGPoint {
        let x = sidePadding + CGFloat(i) * step
        let mirroredX = isArabic ? (width - x) : x
        return CGPoint(x: mirroredX, y: baselineY + yOffsets[i])
    }

    private static let completed: Set<WidgetDayState> = [.done, .saved, .todayDone]

    var body: some View {
        ZStack {
            // Lines first, under the stars.
            ForEach(0..<6, id: \.self) { i in
                if dayStates[i] != .rest {
                    let next = nextNonRestIndex(after: i)
                    if let next {
                        line(from: i, to: next)
                    }
                }
            }
            ForEach(0..<7, id: \.self) { i in
                DayStarView(state: dayStates[i], radius: radius, isToday: i == todayIndex,
                            todayNajimaImageName: todayNajimaImageName,
                            gold: gold, lilac: lilac, night: night,
                            iceFill: iceFill, iceEdge: iceEdge, iceGlow: iceGlow)
                    .frame(width: radius * 2, height: radius * 2)
                    .position(center(i))
            }
        }
        .frame(width: width, height: 158)
    }

    private func nextNonRestIndex(after i: Int) -> Int? {
        var j = i + 1
        while j < 7 {
            if dayStates[j] != .rest { return j }
            j += 1
        }
        return nil
    }

    @ViewBuilder
    private func line(from a: Int, to b: Int) -> some View {
        let bothCompleted = Self.completed.contains(dayStates[a]) && Self.completed.contains(dayStates[b])
        let eitherSaved = dayStates[a] == .saved || dayStates[b] == .saved
        let start = center(a), end = center(b)
        if bothCompleted {
            Path { $0.move(to: start); $0.addLine(to: end) }
                .stroke(eitherSaved ? iceEdge : gold,
                        style: StrokeStyle(lineWidth: eitherSaved ? 2 : 2.2, lineCap: .round))
                .shadow(color: (eitherSaved ? iceGlow : amber).opacity(0.7), radius: 4)
        } else {
            Path { $0.move(to: start); $0.addLine(to: end) }
                .stroke(.white.opacity(0.2), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [2, 4]))
        }
    }
}

// MARK: - One day's star (Dec 28 handoff, section 5's "Day stars" table).
private struct DayStarView: View {
    let state: WidgetDayState
    let radius: CGFloat
    let isToday: Bool
    let todayNajimaImageName: String
    let gold: Color
    let lilac: Color
    let night: Color
    let iceFill: Color
    let iceEdge: Color
    let iceGlow: Color

    var body: some View {
        // Today is Najima herself, in the row in today's own place — no star, no ring or circle
        // of any kind behind/around her (2027-01-01 correction: floating above read as detached
        // from the row; a dashed ring around her read as a second circle). 1.4x a day star's
        // width — clears the neighboring stars, the day label, the number block and the saver chip.
        if isToday {
            Image(todayNajimaImageName)
                .resizable()
                .scaledToFit()
                .frame(width: radius * 2.8, height: radius * 2.8)
        } else {
            dayStar
        }
    }

    private var dayStar: some View {
        ZStack {
            switch state {
            case .done, .todayDone:
                filledStar(fill: AnyShapeStyle(RadialGradient(
                    colors: [Color(red: 1, green: 0.98, blue: 0.9), gold, Color(red: 1, green: 0.84, blue: 0.42)],
                    center: .center, startRadius: 0, endRadius: radius)),
                    stroke: Color(red: 1, green: 0.95, blue: 0.77), glow: gold)
            case .todayOpen:
                // No colored glow yet — nothing's been done today (Lamis, 2027-01-01: "do not show
                // the gold glow before the user has made progress that day").
                FivePointStar()
                    .fill(gold.opacity(0.14))
                    .overlay(FivePointStar().stroke(gold, lineWidth: 2.4))
            case .partlyDone:
                // A dimmer version of the done/saved glow below — real progress, just not all of
                // it, so the glow reads as present but clearly weaker than a fully lit day.
                Circle().fill(gold.opacity(0.16)).blur(radius: radius * 0.6)
                    .frame(width: radius * 2.4, height: radius * 2.4)
                // The left half, always — "not mirrored in Arabic" (handoff section 5) — so this
                // one shape is pinned to .leftToRight regardless of the widget's own RTL setting.
                FivePointStar()
                    .stroke(lilac.opacity(0.55), lineWidth: 1)
                    .overlay(alignment: .leading) {
                        FivePointStar().fill(gold)
                            .mask(alignment: .leading) {
                                Rectangle().frame(width: radius)
                            }
                    }
                    .environment(\.layoutDirection, .leftToRight)
            case .missed:
                FivePointStar()
                    .fill(.white.opacity(0.04))
                    .overlay(FivePointStar().stroke(lilac.opacity(0.72), lineWidth: 2))
            case .saved:
                filledStar(fill: AnyShapeStyle(iceFill), stroke: iceEdge, glow: iceGlow)
            case .rest:
                Circle().fill(night).frame(width: radius, height: radius)
                    .overlay(Circle().stroke(lilac.opacity(0.6), lineWidth: 1))
                Circle().fill(lilac).frame(width: radius * 0.3, height: radius * 0.3)
            case .future:
                Circle().fill(.white.opacity(0.35)).frame(width: radius * 0.3, height: radius * 0.3)
            }
        }
    }

    // Clean star shapes only (2027-01-01: the white crosshair decoration removed on request —
    // no plus/sparkle inside any star).
    private func filledStar(fill: AnyShapeStyle, stroke: Color, glow: Color) -> some View {
        ZStack {
            Circle().fill(glow.opacity(0.35)).blur(radius: radius * 0.6).frame(width: radius * 2.7, height: radius * 2.7)
            FivePointStar().fill(fill)
                .overlay(FivePointStar().stroke(stroke, lineWidth: 2.4))
        }
    }
}

private struct FivePointStar: Shape {
    // 2027-01-01 (visual polish only, same silhouette/size/point-count as before): a perfectly
    // sharp mathematical polygon is what was reading as generic/placeholder rather than a
    // designed asset. Rounding just the 5 outer tips — leaving the 5 inner valleys sharp, the
    // standard treatment for a "soft" star icon — is enough to fix that without touching the
    // outer/inner radius, fill, stroke, glow, or any state/color/behavior above.
    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let outerR = min(rect.width, rect.height) / 2
        let innerR = outerR * 0.42
        let tipRounding = outerR * 0.12

        var points: [CGPoint] = []
        for i in 0..<10 {
            let angle = (Double(i) * .pi / 5) - .pi / 2
            let r = i.isMultiple(of: 2) ? outerR : innerR
            points.append(CGPoint(x: center.x + CGFloat(cos(angle)) * r, y: center.y + CGFloat(sin(angle)) * r))
        }

        var path = Path()
        for i in 0..<10 {
            let current = points[i]
            let isTip = i.isMultiple(of: 2)
            guard isTip else {
                if i == 0 { path.move(to: current) } else { path.addLine(to: current) }
                continue
            }
            let previous = points[(i + 9) % 10]
            let next = points[(i + 1) % 10]
            let toPrevious = CGPoint(x: previous.x - current.x, y: previous.y - current.y)
            let toNext = CGPoint(x: next.x - current.x, y: next.y - current.y)
            let previousLength = hypot(toPrevious.x, toPrevious.y)
            let nextLength = hypot(toNext.x, toNext.y)
            let entry = CGPoint(x: current.x + toPrevious.x / previousLength * tipRounding,
                                 y: current.y + toPrevious.y / previousLength * tipRounding)
            let exit = CGPoint(x: current.x + toNext.x / nextLength * tipRounding,
                                y: current.y + toNext.y / nextLength * tipRounding)
            if i == 0 { path.move(to: entry) } else { path.addLine(to: entry) }
            path.addQuadCurve(to: exit, control: current)
        }
        path.closeSubpath()
        return path
    }
}

// Shared base (section 2) + Streak's own glow ellipse (section 5: centred 0.5W/0.75H, radius
// 0.6W x 0.4H, #6E3F8A at 0.3 — or #3d5f8a in the "saved" state).
private struct StreakSkyBackground: View {
    let saved: Bool

    var body: some View {
        GeometryReader { geo in
            ZStack {
                LinearGradient(
                    colors: [Color(red: 0x27 / 255, green: 0x16 / 255, blue: 0x40 / 255),
                             Color(red: 0x47 / 255, green: 0x29 / 255, blue: 0x5F / 255)],
                    startPoint: .topLeading, endPoint: UnitPoint(x: 0.35, y: 1))
                RadialGradient(
                    colors: [glowColor.opacity(0.3), glowColor.opacity(0)],
                    center: UnitPoint(x: 0.5, y: 0.75), startRadius: 0, endRadius: geo.size.width * 0.6)
                ForEach(0..<26, id: \.self) { i in
                    let x = CGFloat((i * 71 + 11) % 331) / 331 * geo.size.width
                    let y = CGFloat((i * 53 + 7) % 211) / 211 * geo.size.height
                    let r: CGFloat = i % 5 == 0 ? 1.1 : 0.6
                    let o = 0.25 + 0.5 * Double((i * 37) % 100) / 100
                    Circle().fill(.white.opacity(o)).frame(width: r * 2, height: r * 2).position(x: x, y: y)
                }
            }
        }
    }

    private var glowColor: Color {
        saved ? Color(red: 0x3d / 255, green: 0x5f / 255, blue: 0x8a / 255)
              : Color(red: 0x6E / 255, green: 0x3F / 255, blue: 0x8A / 255)
    }
}

struct WahjStreakWidget: Widget {
    let kind: String = "WahjStreakWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: Provider()) { entry in
            StreakWidgetEntryView(entry: entry)
        }
        // Dec 28 handoff, section 9, "Gallery: Streak" row — exact copy, both languages.
        .configurationDisplayName(widgetGallerySystemIsArabic() ? "الستريك" : "Streak")
        .description(widgetGallerySystemIsArabic() ? "أيام الأسبوع على شكل نجوم" : "Your week as stars")
        .supportedFamilies([.systemMedium])
    }
}

#Preview(as: .systemMedium) {
    WahjStreakWidget()
} timeline: {
    SnapshotEntry(date: .now, snapshot: WahjWidgetSnapshot(
        hasHabits: true, habitsDueToday: 3, habitsDoneToday: 1, streak: 12,
        constellationName: "الدب الأصغر", constellationIndex: 0, constellationPoints: 35,
        weekRatios: [], weekDayStates: [.done, .partlyDone, .missed, .saved, .rest, .todayOpen, .future],
        todayWeekdayIndex: 5, saverAvailable: true, isArabic: true, isMale: nil, generatedAt: .now))
    SnapshotEntry(date: .now, snapshot: WahjWidgetSnapshot(
        hasHabits: true, habitsDueToday: 3, habitsDoneToday: 3, streak: 12,
        constellationName: "الدب الأصغر", constellationIndex: 0, constellationPoints: 35,
        weekRatios: [], weekDayStates: [.done, .done, .done, .done, .done, .todayDone, .future],
        todayWeekdayIndex: 5, saverAvailable: true, isArabic: true, isMale: nil, generatedAt: .now))
    SnapshotEntry(date: .now, snapshot: WahjWidgetSnapshot(
        hasHabits: true, habitsDueToday: 2, habitsDoneToday: 0, streak: 6,
        constellationName: "الدب الأصغر", constellationIndex: 0, constellationPoints: 35,
        weekRatios: [], weekDayStates: [.rest, .done, .done, .saved, .done, .todayOpen, .future],
        todayWeekdayIndex: 5, saverAvailable: false, isArabic: true, isMale: nil, generatedAt: .now))
    SnapshotEntry(date: .now, snapshot: WahjWidgetSnapshot(
        hasHabits: true, habitsDueToday: 0, habitsDoneToday: 0, streak: 0,
        constellationName: "الدب الأصغر", constellationIndex: 0, constellationPoints: 35,
        weekRatios: [], weekDayStates: [.missed, .missed, .rest, .future, .future, .future, .future],
        todayWeekdayIndex: 3, saverAvailable: true, isArabic: true, isMale: nil, generatedAt: .now))
    SnapshotEntry(date: .now, snapshot: WahjWidgetSnapshot(
        hasHabits: true, habitsDueToday: 0, habitsDoneToday: 0, streak: 9,
        constellationName: "الدب الأصغر", constellationIndex: 0, constellationPoints: 35,
        weekRatios: [], weekDayStates: [.done, .done, .rest, .done, .done, .rest, .future],
        todayWeekdayIndex: 5, saverAvailable: true, isArabic: true, isMale: nil, generatedAt: .now))
}
