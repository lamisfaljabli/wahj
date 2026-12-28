import SwiftUI

// One habit: a ring button on the right (each tap logs one real completion; the ring fills to
// match actual progress and the icon turns pink once the day's goal is reached), and a favorite
// star on the left. A habit set to more than once a day fills gradually, tap by tap, with its
// own "٣ من خمس مرات" count — not a single tap that jumps straight to done.
struct HabitCard: View {
    var habit: Habit
    var onLog: () -> Void
    var onToggleFavorite: () -> Void
    // Edit and Delete are swipe actions on My Habits' list (Lamis/LamisView.swift), not a ⋯ menu.

    private var isDone: Bool { habit.isDoneToday || habit.isFinished }
    private var ringProgress: Double { habit.isFinished ? 1 : habit.todayProgress }
    private var showsCount: Bool { habit.dailyGoal > 1 && !habit.isFinished }

    // Najima's own brief reaction, right on this card, the moment this habit is done for today.
    @State private var showsCompletionReaction = false

    var body: some View {
        HStack(spacing: 14) {
            ringButton
                .overlay(alignment: .topTrailing) {
                    HabitCompletionReaction(isShowing: showsCompletionReaction)
                        .offset(x: 10, y: -10)
                }

            VStack(alignment: .leading, spacing: 8) {
                Text(habit.name)
                    .font(.headline)
                    .foregroundStyle(AppTheme.text)
                    .strikethrough(habit.isDoneToday, color: Theme.pink)

                // Today: the streak.
                if !habit.isFinished && habit.streak > 0 {
                    Label(dayCountText(habit.streak), systemImage: "flame.fill")
                        .labelStyle(StreakLabelStyle())
                        .font(.caption)
                        .foregroundStyle(AppTheme.text.opacity(0.7))
                }

                journeyRow
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Favorite star, on the left like the original design.
            Button(action: onToggleFavorite) {
                Image(systemName: habit.isFavorite ? "star.fill" : "star")
                    .font(.title)
                    .foregroundStyle(habit.isFavorite ? Theme.starLit : Theme.pink)
                    // Soft glow, only on the filled star.
                    .shadow(color: habit.isFavorite ? Theme.starLit.opacity(0.55) : .clear, radius: 6)
            }
            .accessibilityLabel(habit.isFavorite ? String(localized: "إزالة من المفضلة") : String(localized: "إضافة إلى المفضلة"))
        }
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 24))
        .overlay(
            RoundedRectangle(cornerRadius: 24)
                .stroke(isDone ? Theme.pink.opacity(0.7) : Theme.border, lineWidth: 1)
        )
        .onChange(of: habit.isDoneToday) { wasDone, isDone in
            guard isDone, !wasDone else { return }
            withAnimation(.snappy) { showsCompletionReaction = true }
            Task {
                try? await Task.sleep(for: HabitCompletionReactionTiming.visibleDuration)
                withAnimation(.easeOut) { showsCompletionReaction = false }
            }
        }
    }

    // The whole journey: a thin bar plus "5 of 14 days" (or "journey complete").
    private var journeyRow: some View {
        let progress = Double(habit.completedDays) / Double(max(habit.durationDays, 1))

        return HStack(spacing: 8) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(AppTheme.text.opacity(0.12))
                    Capsule()
                        .fill(Theme.pink)
                        .frame(width: geo.size.width * progress)
                }
            }
            .frame(height: 6)
            .animation(.snappy, value: habit.completedDays)

            Text(habit.isFinished
                 ? String(localized: "اكتملت الرحلة")
                 : journeyDaysText(habit.completedDays, of: habit.durationDays))   // Lamis/DayCountText.swift
                .font(.caption2)
                .foregroundStyle(AppTheme.text.opacity(0.6))
                .fixedSize()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("الرحلة")
        .accessibilityValue(habit.isFinished
            ? String(localized: "اكتملت")
            : journeyDaysText(habit.completedDays, of: habit.durationDays))
    }

    // Each tap logs one real completion, like on the home page; tapping a habit that's already
    // done for the day undoes the most recent tap instead. Taps are ignored (not passed to the
    // card) when today can't change.
    private var ringButton: some View {
        Button {
            if habit.isDoneToday || habit.canLogToday { onLog() }
        } label: {
            ZStack {
                Circle()
                    .stroke(AppTheme.text.opacity(0.12), lineWidth: 4)
                Circle()
                    .trim(from: 0, to: ringProgress)
                    .stroke(Theme.pink, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: habit.icon)
                    .font(.title3)
                    .foregroundStyle(isDone ? Theme.pink : AppTheme.text)

                if showsCount {
                    VStack {
                        Spacer()
                        Text("\(arabicNumber(habit.todayCount))/\(arabicNumber(habit.dailyGoal))")
                            .font(.caption2.bold().monospacedDigit())
                            .foregroundStyle(Theme.pink)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Theme.card, in: Capsule())
                            .offset(y: 8)
                    }
                }
            }
            .frame(width: 58, height: 58)
            .animation(.snappy, value: ringProgress)
        }
        .sensoryFeedback(.increase, trigger: habit.todayCount) { old, new in new > old && !isDone }
        .sensoryFeedback(.success, trigger: habit.isDoneToday) { _, done in done }
        .sensoryFeedback(.decrease, trigger: habit.isDoneToday) { wasDone, done in wasDone && !done }
        .accessibilityLabel(habit.name)
        .accessibilityValue(showsCount
            ? timesDoneText(habit.todayCount, of: habit.dailyGoal)
            : (isDone ? String(localized: "تم") : String(localized: "ما تم بعد")))
    }
}

#Preview("Just completed, multi-time goal") {
    HabitCard(
        habit: Habit(name: "شرب الماء", icon: "drop.fill", days: Set(0...6), reminderEnabled: false,
                     reminderTime: .now, durationDays: 21, dailyGoal: 5, todayCount: 5, isDemo: true),
        onLog: {}, onToggleFavorite: {}
    )
    .padding()
    .background(Theme.bg)
}

// Pink flame icon next to the streak number.
struct StreakLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon.foregroundStyle(Theme.pink)
            configuration.title
        }
    }
}
