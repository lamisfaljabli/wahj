import SwiftUI

// A simple progress recap (UX audit finding #7): a lapsed user had no way to see what they'd
// built besides the current constellation. Four numbers, all already computed elsewhere (no new
// scoring rules, no new persistence beyond what HabitStore/HabitProgress already track) — best
// streak ever, total completions logged, habits whose journey finished, and how many of the
// fourteen constellations are lit. Reached from Settings, same visual language (Theme.card,
// rounded 24, Theme.border) as the rest of that page, not Home's own darker sky styling.
struct StatsView: View {
    @Environment(HabitStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    private var totalCompletions: Int {
        store.log.records.filter(\.isUserCompletion).count
    }

    private var finishedHabits: Int {
        store.habits.filter(\.isFinished).count
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
                    tile(icon: "flame.fill", title: String(localized: "أفضل ستريك"),
                        value: dayCountText(store.bestAppStreak))
                    tile(icon: "checkmark.circle.fill", title: String(localized: "إجمالي الإنجازات"),
                        value: arabicNumber(totalCompletions))
                    tile(icon: "flag.checkered", title: String(localized: "عادات أكملتها"),
                        value: arabicNumber(finishedHabits))
                    tile(icon: "star.fill", title: String(localized: "مجموعات مضيئة"),
                        value: "\(arabicNumber(store.constellations.completedCount)) / \(arabicNumber(HabitProgress.constellationCount))")
                }
            }
            .padding()
        }
        .background { StarryBackground() }
        .hidesTabBar()
        .toolbar(.hidden, for: .navigationBar)
        .environment(\.layoutDirection, appLayoutDirection)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.backward")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(AppTheme.accent)
                    .frame(width: 44, height: 44)
                    .background(WahjGlass(shape: Circle()))
            }
            .accessibilityLabel(String(localized: "رجوع"))
            Text("تقدمك")
                .font(.largeTitle).bold()
                .foregroundStyle(Theme.text)
            Spacer()
        }
    }

    private func tile(icon: String, title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(AppTheme.gold)
            Text(value)
                .font(.title2.bold())
                .foregroundStyle(Theme.text)
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            Text(title)
                .font(.footnote)
                .foregroundStyle(Theme.text.opacity(0.6))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(Theme.border, lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title)، \(value)")
    }
}

#Preview {
    StatsView()
        .environment(HabitStore.preview)
}
