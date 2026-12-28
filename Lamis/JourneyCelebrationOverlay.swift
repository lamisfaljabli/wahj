import SwiftUI

// A shared journey reaching its 100 points is the most social moment Friends has, and today it
// only ever showed as a static "الرحلة مكتملة" label (UX audit finding #5, 2026-12-28) — far less
// fanfare than finishing a personal constellation already gets (Lujain/MySkyView.swift's own
// CelebrationOverlay). This is a separate, independent view (not a shared one with MySkyView's,
// which stays exactly as it is) so the two can't accidentally cross-contaminate: this one only
// ever reads what a shared journey's own page already shows everyone in it (the habit title,
// its star name, its point total) — never a member's personal habits, stars or constellations.
struct JourneyCelebrationOverlay: View {
    let title: String
    let subtitle: String
    var onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date.now

    var body: some View {
        ZStack {
            AppTheme.background.opacity(0.7).ignoresSafeArea()
                .onTapGesture(perform: onClose)

            if !reduceMotion {
                TimelineView(.animation) { context in
                    let elapsed = context.date.timeIntervalSince(start)
                    Canvas { ctx, size in
                        guard elapsed < 2.4 else { return }
                        let center = CGPoint(x: size.width / 2, y: size.height * 0.4)
                        for i in 0..<36 {
                            let angle = Double(i) / 36 * 2 * .pi
                            let distance = elapsed * (120 + Double(i % 4) * 30)
                            let point = CGPoint(x: center.x + cos(angle) * distance,
                                                y: center.y + sin(angle) * distance)
                            let alpha = max(0, 1 - elapsed / 2.4)
                            ctx.fill(Path(ellipseIn: CGRect(x: point.x, y: point.y, width: 4, height: 4)),
                                     with: .color(AppTheme.gold.opacity(alpha)))
                        }
                    }
                }
                .allowsHitTesting(false)
                .ignoresSafeArea()
            }

            VStack(spacing: 12) {
                // Najima's winking star for every completion/success moment, same rule as every
                // other celebration in Wahj (Lujain/MySkyView.swift's own comment states this).
                AnimatedStar(imageName: "starWink", size: 72)
                Text(title)
                    .font(.title2.bold())
                    .foregroundStyle(AppTheme.text)
                    .multilineTextAlignment(.center)
                Text(subtitle)
                    .foregroundStyle(AppTheme.textSecondary)
                    .multilineTextAlignment(.center)
                Button("تم", action: onClose)
                    .foregroundStyle(AppTheme.onAccent)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 50)
                    .background(AppTheme.accent, in: Capsule())
            }
            .padding(22)
            .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 26))
            .padding(.horizontal, 32)
        }
        .environment(\.layoutDirection, appLayoutDirection)
        .accessibilityAddTraits(.isModal)
    }
}

#Preview("Shared journey celebration") {
    ZStack {
        SpaceBackground()
        JourneyCelebrationOverlay(
            title: "اكتملت رحلتكم في \"قراءة ١٠ صفحات\"!",
            subtitle: "الدب الأصغر مكتملة، وكل نجومها مضيئة",
            onClose: {}
        )
    }
}

// Which shared journeys this device has already shown the celebration for — once per journey,
// ever, the same "fire once, remember locally" rule MySkyView's own `celebrated` set already
// uses for personal constellations. A plain device-local setting: no CloudKit/Firestore field,
// no sync, nothing any other member's device reads — each member's own device decides for itself
// whether it still owes them this moment.
enum JourneyCelebrationSeen {
    private static let key = "friends.celebratedJourneys.v1"

    private static func seen(_ defaults: UserDefaults) -> Set<String> {
        Set((defaults.string(forKey: key) ?? "").split(separator: ",").map(String.init))
    }

    static func hasCelebrated(_ journeyID: String, defaults: UserDefaults = .standard) -> Bool {
        seen(defaults).contains(journeyID)
    }

    static func markCelebrated(_ journeyID: String, defaults: UserDefaults = .standard) {
        var updated = seen(defaults)
        updated.insert(journeyID)
        defaults.set(updated.sorted().joined(separator: ","), forKey: key)
    }
}
