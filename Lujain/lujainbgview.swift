import SwiftUI

struct HomeView: View {
    @Environment(HabitStore.self) private var store
    @Binding var selectedTab: Int

    // الاسم من صفحة «وش حاب نناديك؟» والمجموعة من صفحة «اختار نجمتك»
    @AppStorage("displayName") private var displayName = ""
    @AppStorage("selectedStarIndex") private var selectedStar = 0

    @State private var selectedDayID: String
    @State private var isShowingStars = false
    // Empty-state CTA (2026-12-26): opens Add Habit directly, no star logic involved —
    // the Little Dipper is already automatically assigned from onboarding.
    @State private var isShowingAddHabit = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // Completed habits go below the unfinished ones (Lamis/HomeHabitOrder.swift).
    // day id -> habit id -> the done state a just-tapped habit is still placed by.
    @State private var heldHabits: [String: [String: Bool]] = [:]
    // Habits whose row is completing or moving: their taps are ignored meanwhile (habit id -> count).
    @State private var busyHabits: [String: Int] = [:]

    // How long it's been since Home was last open, for today's greeting only (Lamis/DayCountText.swift's
    // homeGreeting, UX audit finding #6). Read once per app session, then immediately refreshed to
    // now — never recomputed while swiping through past days in the week row.
    @AppStorage("home.lastOpenedDate.v1") private var lastOpenedTimestamp: Double = 0
    @State private var daysSinceLastOpen: Int?

    init(selectedTab: Binding<Int> = .constant(0)) {
        _selectedTab = selectedTab
        _selectedDayID = State(initialValue: DayKey.key(for: .now))
    }

    // MARK: - Derived state

    // Days in the swipeable row: up to 30 days back (or from the first habit,
    // whichever is later, so there are no empty days) until the end of this week.
    // The week always shows in full (Saturday ... Friday).
    private var days: [DailyDashboard] {
        let calendar = Calendar.current
        let today = store.today
        let todayIndex = Habit.dayIndex(of: today)
        guard let saturday = calendar.date(byAdding: .day, value: -todayIndex, to: today),
              let monthAgo = calendar.date(byAdding: .day, value: -30, to: today) else { return [] }

        let firstHabit = store.habits
            .filter { !$0.isDemoData }
            .compactMap(\.createdAt)
            .min()
            .map { calendar.startOfDay(for: $0) }
        let start = min(saturday, max(monthAgo, firstHabit ?? saturday))
        let count = (calendar.dateComponents([.day], from: start, to: saturday).day ?? 0) + 7

        let dates = (0..<count).compactMap { offset in calendar.date(byAdding: .day, value: offset, to: start) }
        // One Timeline per habit, built once for this whole range and reused for every day in it
        // (2026-12-30 investigation: this computed property is read twice per draw — once for
        // `selectedDay`, once for `WeekDaysView` — and was rebuilding a Timeline per habit per day).
        let dueByDate = store.dueHabitIDs(for: dates)
        return dates.map { dashboard(for: $0, dueIDs: dueByDate[$0]) }
    }

    // Habits due that day (its weekdays, after it started, journey not finished before it), in the
    // saved order. `dueIDs`, when supplied, is a precomputed due-set for this exact date (see
    // `days` above); nil (the default) falls back to asking HabitStore per habit, exactly as before
    // — used by the single-date call from `toggle(_:)`, where there's no range to reuse across.
    private func dueHabits(on date: Date, dueIDs: Set<UUID>? = nil) -> [DashboardHabit] {
        let calendar = Calendar.current
        let editable = store.canEditCompletion(on: date)
        let isFuture = calendar.startOfDay(for: date) > store.today
        let isToday = calendar.isDateInToday(date)
        return store.habits
            .filter { !$0.isDemoData && (dueIDs?.contains($0.id) ?? store.isDue($0, on: date)) }
            .map { habit in
                let done = store.isCompleted(habit, on: date)
                return DashboardHabit(
                    id: habit.id.uuidString,
                    title: habit.name,
                    points: StarProgress.pointsPerHabit,
                    isDone: done,
                    isEditable: editable,
                    isFuture: isFuture,
                    dailyGoal: habit.dailyGoal,
                    // Only today's live count can be partial; a past day only remembers
                    // whether it was finished, not how many of its taps were logged.
                    todayCount: isToday ? habit.todayCount : (done ? habit.dailyGoal : 0)
                )
            }
    }

    private func dashboard(for date: Date, dueIDs: Set<UUID>? = nil) -> DailyDashboard {
        let calendar = Calendar.current
        let dayIndex = Habit.dayIndex(of: date)
        // Unfinished first, completed after (Lamis/HomeHabitOrder.swift).
        let habits = HomeHabitOrder.arrange(dueHabits(on: date, dueIDs: dueIDs), held: heldHabits[DayKey.key(for: date)] ?? [:])

        let hour = calendar.component(.hour, from: .now)
        let dayLetters = [String(localized: "س"), String(localized: "ح"), String(localized: "ن"), String(localized: "ث"), String(localized: "ر"), String(localized: "خ"), String(localized: "ج")]
        // Varied, but only for today's own header (UX audit finding #6) — a past day in the week
        // row keeps a plain, unvaried greeting, since "welcome back"/milestone wording only makes
        // sense about the present moment, not a day being looked back on.
        let dayKey = DayKey.key(for: date)
        let greeting: String
        if calendar.isDateInToday(date) {
            // Three periods, not two: hour < 12 is morning, hour >= 20 is evening (the same
            // boundary Shared/WidgetSnapshot.swift's NajimaMood already uses), and everything
            // between is afternoon — previously anything not-morning fell straight to the evening
            // wording, so the afternoon showed night-flavored lines like "ليلتك نور" (2027-01-02 fix).
            greeting = homeGreeting(isMorning: hour < 12, isEvening: hour >= 20, name: displayName, dayKey: dayKey,
                                    streakDays: store.appStreak, daysSinceLastOpen: daysSinceLastOpen)
        } else {
            let plain = hour < 12 ? String(localized: "صباح الخير")
                : hour >= 20 ? String(localized: "مساء الخير") : String(localized: "عسى يومك حلو")
            greeting = displayName.isEmpty ? plain : String(localized: "\(plain) يا \(displayName)")
        }

        return DailyDashboard(
            id: dayKey,
            weekdaySymbol: dayLetters[dayIndex],
            dayNumber: arabicNumber(calendar.component(.day, from: date)),
            greeting: greeting,
            dateText: date.formatted(
                .dateTime.weekday(.wide).day().month(.wide).locale(appLocale)
            ),
            // ستريك التطبيق من سجل الإنجازات وبالتاريخ الحقيقي، لا اليوم المعروض.
            streakDays: store.appStreak,
            goalPoints: habits.count * StarProgress.pointsPerHabit,
            habits: habits
        )
    }

    private var selectedDay: DailyDashboard? {
        days.first { $0.id == selectedDayID }
    }

    private var isTodaySelected: Bool { selectedDayID == DayKey.key(for: store.today) }

    // Never added a single real habit yet, on any day — reused by both the empty-state
    // card swap and dayNote(for:) below, so the two stay in agreement by construction.
    // HabitStore.hasRealHabits(in:) is the exact same formula, reused rather than duplicated so
    // the launch intro's own no-habits decision can never drift from Home's again (2026-12-30
    // evaluation: it previously used `points > 0`, which disagreed with Home for anyone with a
    // habit and 0 points).
    private var hasRealHabits: Bool { HabitStore.hasRealHabits(in: store.habits) }

    // The chosen constellation (from «اختار نجمتك»).
    private var constellationIndex: Int {
        min(max(selectedStar, 0), HabitProgress.constellationCount - 1)
    }

    // Only today's completion can be changed from the home page. The checkmark shows first; about
    // 0.4 s later the habit moves to its place (completed habits below). Meanwhile taps on this row,
    // then on the rows that move, are ignored, so a quick second tap can't undo it or complete the
    // habit sliding into its place. The other rows stay tappable.
    private func toggle(_ row: DashboardHabit) {
        guard row.isEditable, busyHabits[row.id] == nil,
              let habit = store.habits.first(where: { $0.id.uuidString == row.id }) else { return }
        let dayID = DayKey.key(for: store.today)
        busyHabits[row.id, default: 0] += 1
        heldHabits[dayID, default: [:]][row.id] = row.isDone
        store.toggleDone(habit)

        Task {
            try? await Task.sleep(for: HomeHabitOrder.moveDelay)
            let due = dueHabits(on: store.today)
            var held = heldHabits[dayID] ?? [:]
            let before = HomeHabitOrder.arrange(due, held: held)
            held[row.id] = nil
            let moving = HomeHabitOrder.moving(from: before, to: HomeHabitOrder.arrange(due, held: held))
            for id in moving { busyHabits[id, default: 0] += 1 }
            withAnimation(reduceMotion ? nil : .spring(duration: HomeHabitOrder.moveDuration)) {
                heldHabits[dayID]?[row.id] = nil
                if heldHabits[dayID]?.isEmpty == true { heldHabits[dayID] = nil }
            }
            try? await Task.sleep(for: .seconds(HomeHabitOrder.moveDuration))
            for id in moving { release(id) }
            release(row.id)
        }
    }

    private func release(_ id: String) {
        let count = (busyHabits[id] ?? 1) - 1
        busyHabits[id] = count > 0 ? count : nil
    }

    private var constellationProgress: ConstellationProgress {
        ConstellationProgress(totalPoints: store.constellations.total)
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            Group {
                if let selectedDay {
                    dashboard(for: selectedDay)
                } else {
                    ContentUnavailableView(
                        String(localized: "ما فيه بيانات"),
                        systemImage: "calendar"
                    )
                    .foregroundStyle(AppTheme.text)
                }
            }
            .background { StarryBackground().environment(\.meteorLane, .home) }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: $isShowingStars) {
                // «سمائي»: نفس تجربة تبويب «نجمتي» مع زر رجوع
                MySkyView(selectedTab: $selectedTab, showsBackButton: true)
            }
            // Add Habit opens as a bottom sheet, the same everywhere (Lamis/LamisView.swift,
            // Wahj/StarSelectionView.swift) — no new presentation style introduced here.
            .sheet(isPresented: $isShowingAddHabit) {
                AddHabitView()
            }
        }
        .environment(\.layoutDirection, appLayoutDirection)
        // If the app stays open past midnight, move the selection to the new day.
        .onChange(of: store.today) { oldDay, newDay in
            if selectedDayID == DayKey.key(for: oldDay) {
                selectedDayID = DayKey.key(for: newDay)
            }
        }
        // Once per app session: notes how long it's been since Home was last open (today's
        // greeting only), then refreshes the saved date to now.
        .task {
            if lastOpenedTimestamp > 0 {
                let last = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: lastOpenedTimestamp))
                let today = Calendar.current.startOfDay(for: .now)
                daysSinceLastOpen = Calendar.current.dateComponents([.day], from: last, to: today).day
            }
            lastOpenedTimestamp = Date.now.timeIntervalSince1970
        }
    }

    private func dashboard(for day: DailyDashboard) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            DashboardHeader(
                greeting: day.greeting,
                dateText: day.dateText,
                streakDays: day.streakDays,
                // Najima's word on today's habits left (Phase 4); only on today, when it has habits.
                habitsLeft: isTodaySelected && !day.habits.isEmpty
                    ? day.habits.filter { !$0.isDone }.count : nil,
                // The same streak card again after a missed day (Lamis/StreakCard.swift); it shows the
                // restore, or that this month's was used, as when it first appeared.
                onRestoreStreak: store.streakRestoreDay != nil ? { store.isStreakCardRequested = true } : nil
            )
            // الإعدادات (المظهر، الحساب وتسجيل الخروج) في الزاوية المقابلة للتحية، وبجنبها
            // اختصار لصفحة التقدم (Lamis/ProgressShortcutButton.swift، UX audit).
            .overlay(alignment: .topTrailing) {
                HStack(spacing: 10) {
                    ProgressShortcutButton()
                    SettingsButton()
                }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // Before any real habit exists, there's nothing to show progress on yet
                    // (the Little Dipper is already assigned automatically — this just hasn't
                    // started). Everything below (week strip, habits section) is unchanged.
                    if hasRealHabits {
                        Button {
                            isShowingStars = true
                        } label: {
                            HomeConstellationCard(
                                index: constellationIndex,
                                points: store.constellationPoints(constellationIndex),
                                nextUnlocked: !store.constellations.openIndices.isEmpty
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    } else {
                        FirstHabitPrompt { isShowingAddHabit = true }
                    }

                    WeekDaysView(days: days, selectedDayID: $selectedDayID)
                        .environment(\.layoutDirection, appLayoutDirection)

                    HabitsSection(
                        habits: day.habits,
                        title: habitsTitle(for: day),
                        note: dayNote(for: day),
                        onToggle: toggle
                    )
                    .padding(.horizontal, -20)
                    .padding(.bottom, 24)
                    .environment(\.layoutDirection, appLayoutDirection)
                }
            }
            .scrollIndicators(.hidden)
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .padding(.horizontal, 20)
        .padding(.top, 25)
        // The tab bar is drawn once by RootView (Lamis/RootView.swift), so it stays still between tabs.
        .padding(.bottom, 8)
        // A3 (final work order): the returning-with-habits launch intro waits for this, capped at
        // 1.2s, before starting the word's dissolve — so the freeze (whatever still causes it)
        // can never eat the dissolve/flight frames again. Fires once, the first time Home's own
        // content actually appears, never guessed from a fixed delay.
        .onAppear { LaunchIntroCoordinator.shared.setHomeFirstDrawReady() }
    }

    // «عاداتك اليوم» only on today; another day shows its name («عادات الأحد»).
    private func habitsTitle(for day: DailyDashboard) -> String? {
        if isTodaySelected { return String(localized: "عاداتك اليوم") }
        // The day id is "yyyy-MM-dd" in the device's time zone (DayKey).
        let parts = day.id.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              let date = DayKey.calendar().date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
        else { return nil }
        let weekday = date.formatted(.dateTime.weekday(.wide).locale(appLocale))
        return String(localized: "عادات \(weekday)")
    }

    private func dayNote(for day: DailyDashboard) -> String? {
        if day.habits.isEmpty {
            // A different message than "none due today", which already has habits
            // elsewhere (2026-12-23, her request) — though the empty-state card above
            // now carries the primary first-habit invitation, so this note stays secondary.
            if !hasRealHabits {
                return byGender(male: String(localized: "لسى ما ضفت عادات"),
                                 female: String(localized: "لسى ما ضفتي عادات"))
            }
            return String(localized: "ما عندك عادات في هذا اليوم")
        }
        if isTodaySelected { return nil }
        return day.habits.first?.isFuture == true
            ? byGender(male: String(localized: "ما تقدر تنجز عادات يوم ما جاء"), female: String(localized: "ما تقدرين تنجزين عادات يوم ما جاء"))
            : String(localized: "الأيام اللي راحت للعرض بس")
    }
}

// MARK: - Header

struct DashboardHeader: View {
    let greeting: String
    let dateText: String
    let streakDays: Int
    var habitsLeft: Int? = nil
    // Set while a missed day can still be restored: the streak opens the streak card again
    // (Lamis/StreakCard.swift). Otherwise the streak is only shown, as before.
    var onRestoreStreak: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(greeting)
                .font(.title)
                .bold()
                .foregroundStyle(AppTheme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                // يبعد عن زري الإعدادات والتقدم اللي في نفس السطر
                .padding(.trailing, 106)

            Text(dateText)
                .font(.headline)
                .fontWeight(.medium)
                .foregroundStyle(Theme.pink.opacity(0.8))

            HStack(alignment: .center, spacing: 10) {
                if let onRestoreStreak {
                    Button(action: onRestoreStreak) { streakCapsule }
                        .buttonStyle(.plain)
                        .accessibilityHint(byGender(male: String(localized: "تقدر ترجّع الستريك مرتين في الشهر."),
                                                    female: String(localized: "تقدرين ترجّعين الستريك مرتين في الشهر.")))
                } else {
                    streakCapsule
                }

                Spacer(minLength: 0)

                // Najima with how many of today's habits are left (Lamis/DayCountText.swift).
                // 2026-12-30 evaluation: the returning launch's drawn Najayma flies to this exact
                // spot and the approved design has the capsule open "around her" as she arrives —
                // so the whole capsule (not just her star) stays hidden until
                // `capsuleRevealReady` (LaunchIntroView.swift flips it as she's finishing her
                // flight, same `cap` timing as the approved capsule-opening window), instead of
                // sitting there with its own `starWink` the entire time she's still flying in.
                if let habitsLeft, LaunchIntroCoordinator.shared.capsuleRevealReady {
                    HStack(spacing: 6) {
                        Image("starWink")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 30, height: 30)
                            .accessibilityHidden(true)
                            // A5 (final work order): the launch intro's drawn Najayma flies to
                            // here — report the real center so it doesn't have to guess from a
                            // fixed approximation.
                            .onGeometryChange(for: CGPoint.self) { proxy in
                                let frame = proxy.frame(in: .global)
                                return CGPoint(x: frame.midX, y: frame.midY)
                            } action: {
                                LaunchIntroCoordinator.shared.setHomeCapsuleStarCenter(LaunchIntroReferenceSpace.convert($0))
                            }
                        Text(habitsLeftText(habitsLeft))
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(AppTheme.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .padding(.leading, 6)
                    .padding(.trailing, 12)
                    .padding(.vertical, 4)
                    .background(Theme.card, in: Capsule())
                    .overlay(Capsule().stroke(Theme.border, lineWidth: 1))
                    .accessibilityElement(children: .combine)
                    .transition(.opacity.animation(.easeIn(duration: 0.32)))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var streakCapsule: some View {
        HStack(spacing: 6) {
            Image(systemName: "flame.fill")
            Text(streakDaysText(streakDays))   // Lamis/DayCountText.swift
                .font(.subheadline)
            // A restore is waiting: a small gold mark says the streak can be tapped.
            if onRestoreStreak != nil {
                Image(systemName: "arrow.counterclockwise")
                    .font(.caption.bold())
                    .foregroundStyle(AppTheme.gold)
                    .accessibilityHidden(true)
            }
        }
        .foregroundStyle(AppTheme.points)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Theme.card)
        .clipShape(Capsule())
        .overlay {
            Capsule()
                .stroke(Theme.border, lineWidth: 1)
        }
    }
}

// MARK: - First-habit empty state

// Replaces the constellation card until the first real habit exists (2026-12-26). Najima and
// her orbit sit directly on Home's own StarryBackground (already drawn behind this whole page),
// not a separate card — the Little Dipper is already assigned automatically; this only invites
// the first habit, never a star decision.
//
// The orbit is a single, self-contained ring drawn directly here (2026-12-27, her correction) —
// NOT the shared OrbitRings component, which draws its own circle/ellipse at fixed large absolute
// sizes (~342pt) regardless of any outer .frame() applied to it. At this screen's compact scale
// that overflowed into StarryBackground's own decorative circles, reading as competing/overlapping
// lines instead of one calm orbit. OrbitRings itself is untouched and still used as-is everywhere
// else (My Sky, Missed Habit).
struct FirstHabitPrompt: View {
    var onAddHabit: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            najima
            text
            button
        }
        .frame(maxWidth: .infinity, minHeight: 260)
        .accessibilityElement(children: .combine)
    }

    // No orbit (2026-12-27, her final direction): Najima floats alone with her soft gold
    // glow, nothing riding around her — calmer, nothing to compete with the text/button below.
    // 2026-12-30 evaluation (second pass): the glow circle was never gated at all, so it stayed
    // visible through the gap even once her image was hidden — both now wait for the same signal,
    // which LaunchIntroView.swift flips the instant the drawn Najayma's own soft-fade finishes
    // (`najimaHandoffReady`, timed to land before Home's title is readable), not whenever the
    // whole intro happens to finish.
    private var najima: some View {
        ZStack {
            if LaunchIntroCoordinator.shared.najimaHandoffReady {
                Circle()
                    .fill(RadialGradient(colors: [AppTheme.gold.opacity(0.26), .clear],
                                         center: .center, startRadius: 0, endRadius: 95))
                    .frame(width: 190, height: 190)

                AnimatedStar(imageName: "starWink", size: 112)
            }
        }
        .frame(width: 190, height: 190)
        .accessibilityHidden(true)
        .animation(.easeIn(duration: 0.12), value: LaunchIntroCoordinator.shared.najimaHandoffReady)
        // Item 3 (approved pass, second iteration): the launch intro's no-habits ending fades out
        // at this exact spot (not a fixed approximation) so it reads as one continuous character
        // instead of a replacement — reported even while hidden (`najimaHandoffReady == false`),
        // since the intro needs this position before the handoff happens, not after.
        .onGeometryChange(for: CGPoint.self) { proxy in
            let frame = proxy.frame(in: .global)
            return CGPoint(x: frame.midX, y: frame.midY)
        } action: {
            LaunchIntroCoordinator.shared.setHomeEmptyStateNajimaCenter(LaunchIntroReferenceSpace.convert($0))
        }
    }

    private var text: some View {
        VStack(spacing: 5) {
            Text("نور سماءك بأول نجمة")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(AppTheme.text)
            Text(byGender(
                male: String(localized: "أضف أول عادة تنور فيها سماءك."),
                female: String(localized: "أضيفي أول عادة تنورين فيها سماءك.")
            ))
                .font(.system(size: 14))
                .foregroundStyle(AppTheme.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 24)
        }
    }

    private var button: some View {
        Button(action: onAddHabit) {
            Text(byGender(male: String(localized: "أضف أول عادة"), female: String(localized: "أضيفي أول عادة")))
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(AppTheme.background)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(AppTheme.accent, in: Capsule())
        }
        .buttonStyle(.plain)
        .compositingGroup()
        .shadow(color: AppTheme.accentShadow, radius: 0, y: 5)
        .padding(.horizontal, 8)
    }
}

#Preview {
    HomeView()
        .environment(HabitStore.preview)
}

#Preview("Empty: no habits yet") {
    HomeView()
        .environment(HabitStore(previewHabits: []))
}
